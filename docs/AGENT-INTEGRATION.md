# Agent integration

> Updated for the V2 board in Wave 8 (8.6).

How Mel finds, runs and recovers Claude Code. The MVP supports Claude Code only; Codex comes later as a second `AgentAdapter` (notes at the end). This is the riskiest part of the product: the CLI changes often. Flags marked verified were observed on Claude Code 2.1.311 (see [research/CLAUDE-CODE-CLI.md](research/CLAUDE-CODE-CLI.md), with real recorded fixtures). Anything else must be verified in task M1 1.1.

## Detection

1. Build the search list: login-shell `PATH` (`$SHELL -l -i -c 'printf %s "$PATH"'`, 5 s timeout, ignore shell noise before the last line), then the configured extra paths (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, `~/.npm-global/bin`, `~/.bun/bin`), then a per-agent override from Settings.
2. Find the first executable `claude` in the list. Resolve symlinks for display only; run the path as found.
3. Run `<exe> --version` (timeout 5 s) to confirm it works and record the version.
4. Check authentication (below). Result: `ready`, `notSignedIn`, `missing`, `broken(error)`.

Run detection off the main actor; show "Checking" until it finishes. Re-run when the app becomes active after a Sign In.

### Authentication check

- Verified: when signed out, any `claude -p` run ends in ~50 ms at no cost with `result.is_error: true`, `terminal_reason: "api_error"`, `result: "Not logged in · Please run /login"`. Match on `is_error` + "Not logged in".
- Verified (2.1.311): `claude auth status` prints JSON for free, exit 0 when signed in and 1 when signed out. Read `loggedIn`; `authMethod` must be `claude.ai` (subscription). Use it for detection instead of a probe run.
- Login command (opened in Terminal): `claude auth login`.

## Running a stage

Common invocation rules:

- Working directory: the project folder (parent of `specs/` and `.mel/`), so the agent can read existing code and attachments.
- Environment: `HOME`, `USER` (verified: without `USER` the CLI reports "Not logged in"), login-shell `PATH`, `TERM=dumb`, `NO_COLOR=1`. Nothing else: an allowlist, never the app's own environment.
- **Subscription only, never the API.** Claude Code must run on the user's Claude subscription (their `claude` sign-in). The allowlist above keeps out `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`, `CLAUDE_CODE_USE_BEDROCK`, `CLAUDE_CODE_USE_VERTEX` and similar, which would switch the CLI to API billing. Check the `init` record: `apiKeySource` must be `"none"`; otherwise stop the run and show an error.
- Prompt goes through **stdin**, not argv (length limits, escaping).
- New process group (`setpgid`) so stop signals reach child processes.
- Tools: no file writes, no shell. Reads of the project folder are allowed.
- Output: newline-delimited JSON on stdout; stderr captured (last 64 KB) for "Show Details".

### Claude Code

Verified read-only vector (2.1.311):

```
claude -p \
  --output-format stream-json --verbose \
  --input-format text \
  --restricted --strict-mcp-config \
  --tools Read,Glob,Grep \         # --tools "" when AgentRequest.allowsTools is false (init then lists tools: [])
  --permission-mode manual --permission-prompts none \
  --disable-slash-commands --no-chrome \
  --model claude-opus-5-5 \        # claude-sonnet-5-5 for AgentModel.light: intake, check, project context
  [--resume <session_id>]           # verified; drop --no-session-persistence to allow it
  [--no-session-persistence]        # for one-shot runs that will never be resumed
```

Also verified (2.1.311), and part of every stage run:

- `--include-partial-messages`: emits `stream_event` records with `text_delta`. Whole `assistant` messages still arrive, so take text **only from the deltas**, and tool calls (activity steps) from the `assistant` blocks.
- `--append-system-prompt <stage contract>`: works with the read-only vector above.

Record mapping:

- `system/init` → `session(id)` (stored for `--resume`).
- `stream_event` text deltas (if enabled) or `assistant` `text` blocks → `text`.
- `assistant` `tool_use` blocks (`Read`, `Glob`, `Grep`) → `step("read specs/PRODUCT.md")`.
- `rate_limit_event` → remember `rate_limit_info.resetsAt` (Unix seconds) for the usage-limit message.
- `result` → `done`, or when `is_error`, classify (signed out, usage limit, other). Before either, `result.usage` → `usage(tokens:)`: `output_tokens + input_tokens + cache_creation_input_tokens` (OQ #26; cache reads don't count). `SpecSession` adds it to `Spec.tokens[step]` in `state.json`; steps are `questions`, one per file, `checks` (the contradiction check) and `changes` (change runs, rewrites). The project context run belongs to no spec and isn't counted. A run stopped before its `result` isn't counted.
- An unknown `--resume` session fails at once with an error result: run fresh.
- Ignore every other record type. Decode only the fields above.

## Stage protocols

Two kinds of stage output. Every run uses the same read-only invocation above; only the prompt changes. Fixtures for every shape below are in `MelKit/Tests/MelAgentTests/Fixtures/` (recorded 2026-11-23 on 2.1.311 with core's prompts in `MelKit/Sources/MelSpec/Prompts/`; [research/v2-prompts/](research/v2-prompts/) has the inputs and scripts to re-record).

### Structured (JSON) stages

The agent returns one JSON object as the final `result` text; Mel decodes it. No schema flag: ask for "one JSON object and nothing else". Verified: the model sometimes wraps the object in a ```json fence (the analyze recording), so decoders take the outermost `{…}`. If decoding fails, show the error with a Retry button.

| Run | When | Prompt gets | Returns | Decoder | Fixture | Time |
|---|---|---|---|---|---|---|
| Project scan | after Start, in the background; Settings › Specs › Read Again | repo (agent reads it), `mode` | `{"product", "tech", "structure", "principles"}`: Markdown that Mel writes as `specs/project/` PRODUCT.md and ARCHITECTURE.md (the fixture also has the `read` and `sources` keys asked for until 12.1, now ignored) | `ProjectScan.decode` | `project-context` | ~22 s, 9 turns |
| Intake | a new spec's board opens | context, idea, size and its files, attachment paths, topics, question count, kinds | `{"name", "coverage": [CoverageItem], "questions": [question]}`, every intake question at once | `Intake.decode` | `intake` | ~16 s |
| Ask Mel | the user asks about the intake question on screen (V2-42, OQ #54) | context, idea, answers, the question and its options, the talk so far, the new question; no tools, not in the conversation | plain text, at most 120 words; optional `Good:`, `Watch out:` and `Use: 2` lines | `AskReply.parse` | none (plain text; `AskTests`) | a few s |
| Check | after the last file; "Check again" | every written file inline, the contradictions still open | `{"issues": […]}`, contradictions only | `AnalyzeResult.contradictions(in:)` | `analyze` | ~28 s, 1 turn, no tools |
| Change | card answers, Tell Mel, Update, Remove, Restore | the requests, every written file inline, attachment paths | `{"edits": [{"file", "old", "new"}]}` | `Change.decode` | `change` | no tools without attachments |

Field rules:

- **Question** (intake and draft trailer): `{"id", "title", "about", "why", "shapes", "options": [{"label", "note", "suggested"}]}` (`about`: the topic in two or three words, optional, shown on the card). `options: []` takes a typed answer. Exactly one option has `suggested: true`. The card adds "Something else…".
- **Coverage item** (intake): `{"label", "state"}`, `state` `covered` or `notYet`.
- **ProjectContext.structure** has `## Modules` with lines `- Name — path` (em dash).
- **Analyze reply** (8.3): `{"issues": [{"id", "location", "text", "ids", "actions"}]}`, contradictions only. `ids` lists the requirements it is about (may be `[]`); exactly 2 actions `{"label", "fix", "files": [DocKind]}`, the second primary. Everything else in `AnalyzeResult` is Mel's own check by ID, with no agent (`AnalyzeResult.coverage`): the coverage rows (task = an ID in a task's `Covers`, test = that task has `Verify`, screen = an ID on a flow's `Covers` line or in the screens table), the stats, and a `noTask` / `qualityNotCovered` issue for each P1 criterion or quality requirement without a task. P2/P3 criteria need no task. `AnalyzeResult.add` puts the contradictions first and marks their rows `conflict`. `scopeCreep` is no longer produced.

- **Change** (board, `change.md`): `{"edits": [{"file", "old", "new"}]}`, a Patch across the written files; `file` is a `DocKind` raw value (a file name is accepted). `Change.apply` places every edit or none; `unplaced(in:)` names the files that need "Rewrite FILE". One run serves all waiting requests (`Spec.changeRequests`: card answers and issue fixes) or one Tell Mel, Update or Remove request. It runs in the spec's conversation, with the same tools as the drafts.
- **Patch**: the edits of one file, `{"edits": [{"old", "new"}]}`. `Patch.apply` replaces each `old` with `new`, in order; `old` must occur exactly once, character for character. `Change` applies one per file (fixture `revise` is a recorded one-file patch run).

The check passes the files inline and runs with `allowsTools: false` (`--tools ""`). The prompt must then say not to read files: with no tools and a prompt that invites reading, the model writes tool calls as plain text and the run never finishes (seen: 11+ min).

### The spec's conversation (OQ #36)

Drafts, changes, rewrites and continues are turns of one Claude Code conversation per spec (`Spec.conversation`), resumed with `--resume <id>` and stored (no `--no-session-persistence`). Each turn reads what the conversation already holds from the prompt cache (1 hour on a subscription), instead of Mel sending it again; fixture `resumed-change`: 10.4k tokens read from the cache, 1.6k counted.

- A prompt carries only the files the conversation hasn't seen as they are now (`Conversation.unseen`, by fingerprint); the rest are named as unchanged, "with the edits you sent since applied". Project context and idea go in the first turn only.
- Seen: a file it drafted or rewrote, the edits it sent once placed, a file a prompt sent. Forgotten: the files of edits that weren't placed or a reply that couldn't be read. An edit by hand, Undo, a scope move or Remove changes the text, so it goes again by itself.
- Every turn uses the same model (`main`) and tools (`Read,Glob,Grep`): changing either invalidates the cache. Intake, check and project context run on their own, without the conversation.
- Past 400,000 characters (`Conversation.limit`) the next turn starts a new conversation with everything it needs, before Claude Code would compact it. An unknown session does the same.

### Change runs (OQ #25, #31)

Every change after a file is written runs `change.md` once over all written files: the card answers given since (together, once no card is open), one Tell Mel request, Update after an edit by hand, Remove and Restore. Mel places the edits and writes the files; everything outside them stays word for word. Nothing streams into a file, so a stopped run leaves the files untouched.

Unplaced: nothing changes. `Spec.unplacedChange` keeps the reply and names the files where an edit didn't fit; the board offers "Rewrite FILE" (with the tokens that file's draft cost) or Cancel. Rewrite runs `rewrite.md`, a streaming whole-file stage like drafting, for one file; when no unplaced file is left, the edits that did fit go in. It is the only way a whole file is written again. Cancel drops the change and hands a typed request back to Tell Mel.

### Streaming Markdown stages (drafting, rewrite)

The agent outputs only the file's Markdown; Mel shows the text deltas live and saves the final `result`. One comment is stripped before saving (and `<!-- mel:step N -->` lines, which drafts wrote before 0.5):

- **Gap questions**: at most one trailing `<!-- mel:questions` + newline + JSON array of up to 6 questions (shape above; the model may leave out `shapes`, which then defaults to the file's kind) + newline + `-->` at the very end. Absent when there are no gaps. They become cards in "Mel needs you", next to one card per `[!OPEN QUESTION]` callout left in the file.

The trailer is **split across text deltas** (recorded: `"<!-"` + `"- mel:questions\n["`). Strip from the accumulated text, never per delta, and hold back a trailing partial `<!--` from the live preview until it closes.

The prompt lists the file kind's steps (`DocKind.draftSteps`) as a writing checklist; nothing reports progress through them.

### Attachments

New and Tell Mel copy files into `specs/<slug>/.mel/attachments/`; prompts list their paths relative to the project folder, and the agent opens them with Read. Verified under the read-only flags (fixture `attachments`): a `.log` comes back as numbered text, a `.png` as an `image` tool result the model describes. The files are inside the working directory, so no extra permission or `--add-dir` is needed. The step line reads `read attachments/<file>`.

### Build runs (V2-17, OQ #39–42)

Run on Build starts one task in the project folder with `--tools Read,Glob,Grep,Edit,Write,Bash`, `--permission-mode manual --permission-prompts none` and `--allowedTools Edit(//<project>/<folder>/**) Write(//<project>/<folder>/**)` and `chmod +x` there for each `Changes` folder (the whole project when it names none; absolute, since a relative rule follows the shell's directory after a `cd`), `Bash(sh specs/<slug>/.mel/checks/task-N.sh)` (the Verify line in a script Mel writes before the run: Claude Code allows a compound command only part by part), `Edit` / `Write` of `//<project>/.gitignore`, `Bash(git add *)`, `Bash(git restore --staged *)`, `Bash(git rm --cached *)`, `Bash(git commit *)` (a check that installs, like pnpm's `node_modules`, would otherwise leave a commit it can't make). Plus what the user allowed (`.mel/allowed.txt` and Allow for this task, as rules). Anything else goes to Mel: `--permission-prompts host --permission-prompt-tool mcp__mel__approve --mcp-config` with Mel's own MCP server (`PermissionServer`: Streamable HTTP on 127.0.0.1, a random path, one tool `approve` taking `{tool_name, input, tool_use_id}` and answering `{"behavior":"allow","updatedInput":…}` or `{"behavior":"deny","message":…}` as text content). The reply is server-sent events with `notifications/progress` every 30 s while the user decides, and `MCP_TOOL_TIMEOUT=1800000` is in the environment: without both, Claude Code gives up after 60 s (300 s with the variable alone) and the model retries; with both, a 7-minute wait went through (2026-11-28). The runner's no-output watchdog holds off while an ask waits. Mel denies after 25 minutes, when the run ends, and for files in `specs/` or `.mel/`. A Deny is listed in the result's `permission_denials` (`AgentEvent.denied`). Fixture: `claude-2.1.311-permission-mcp.jsonl` (the requests Claude Code sends: `server/discover`, `initialize`, `notifications/initialized`, `tools/list`, `tools/call`). `--model` is Settings › Agents › Models › Building (Sonnet 5.5 by default) with `--effort medium`. Every run sets `--model` and `--effort` (OQ #30): the spec's conversation Opus medium on every turn, intake Sonnet low, the check Sonnet medium, the project context Haiku low. The session persists; Run again after Stop resumes it. The prompt is the task's prompt plus `runPrompt`'s rules; the reply ends with `{"works":[{"text","id"}],"decisions":[{"title","why","options"}],"notDone","refused"}` (`BuildReport.parse` takes the last `{"works"` object; a work as a plain string and a decision with `instead` still parse). `id` is the criterion a work meets; `options` is the chosen way first, then at most two others (OQ #52). Before each step the run writes `Status: what it does — what it means for users`; Mel shows the last one as the running part's live sentence (`BuildStatus.last`, from the text deltas, about 20 tokens a step). Steps (`write`, `edit`, `run <command>`) are shown as plain lines and the 4 steps (`BuildPhase`) in Swift. A run may instead end with `{"question":{"title","why","options":[{"label","means","suggested"}]}}` (only for what users see or what is hard to undo; `BuildQuestion.parse`): the task waits as `.asking`, the answer goes into DECISIONS.md and resumes the same session with `answerPrompt`. Claude Code 2.1.311 has no `--max-turns`: Mel stops a run after 200 steps. Before a run Mel switches to `mel/<slug>` and refuses over uncommitted changes outside `specs/<slug>` and `.mel` (commit or stash). Fixture: `claude-2.1.311-build-run.jsonl`.

## Prompts

Prompts are Markdown files in the app bundle (`MelKit/Sources/MelSpec/Prompts/`) with `{{placeholders}}` filled by plain string replacement (`Prompt.build`), owned by core; the placeholders per prompt are pinned in `PromptTests.placeholdersPerPrompt`. Every prompt includes the four project context files (`ProjectContext.promptText`) when they exist.

Drafting prompts: open questions (`> [!OPEN QUESTION]`) and assumptions (`> [!ASSUMPTION]`) may be written into a file. With "Let Mel guess small details" off, gaps become open questions instead of assumptions. Questions the user skipped ("Skip, write the plan now", "Write it now") are passed as "decide and mark as assumption". With a spec language set, `language.md` is appended to every prompt of that spec.

## Failure classification

| Signal | StopReason | User copy |
|---|---|---|
| `rate_limit_event.status` not `allowed`, or error result mentioning a limit; reset time from `resetsAt` | `usageLimit(resetsAt)` | "…your plan's usage limit was reached. This is a limit on your Claude account, not a problem with the spec." |
| `is_error` + "Not logged in" | `signedOut` | "Claude Code is signed out. Sign in again, then resume." + Sign In… |
| Non-zero exit, no recognized error | `crashed` | "Claude Code stopped unexpectedly." + Show Details |
| No stdout for 120 seconds | `timeout` | "Claude Code stopped responding." |
| User pressed Stop | `user` | The board's "Paused" banner |

Keep the matching strings in one table in the adapter, covered by fixture tests.

## Recovery

- **Resume** (the stopped banner): a cut-off draft runs the `continue` prompt with `--resume <sessionID>` from its last complete section; an unknown session writes the file again. A stopped change or check runs again. For a usage limit with a known `resetsAt`, Resume waits for it and posts a notification then. No automatic runs.
- **Finish it myself**: the cut-off file counts as written and opens for editing; the board goes on from there.

## GitHub CLI (OQ #44)

Mel reaches GitHub through the user's `gh` (found in `/opt/homebrew/bin`, `/usr/local/bin` or Settings › Agents' extra paths), never with a token of its own. Every call runs with `GH_PROMPT_DISABLED=1` and `NO_COLOR=1`, off the main actor (`MelSystem/GitHub.swift`); outputs are read by `MelSpec/GitHub.swift`, tested in `GitHubTests` and `GitHubCLITests` (shapes recorded from gh 2.96.0).

| What | Call |
|---|---|
| Signed in? | `gh api user --jq .login` (empty or failing: signed out) |
| Sign in (GH-1b) | `gh auth login --web --git-protocol https --hostname github.com`; without a terminal it prints `! First copy your one-time code: XXXX-XXXX` and waits; Mel shows the code and opens `https://github.com/login/device` |
| Repos (GH-1) | `gh repo list --limit 30 --json nameWithOwner,isPrivate,isEmpty,primaryLanguage,updatedAt,url` |
| Clone | `gh repo clone owner/name ~/Developer/name` |
| New repo (GH-2, GH-3) | `git init` if needed, then `gh repo create name --private\|--public --source <folder> --remote origin` (`--push` once there is a commit) |
| Existing empty repo (GH-3) | `git remote add origin <url>`, then a push of the current branch |
| Push (GH-4) | `git -c credential.helper= -c credential.helper='!<gh> auth git-credential' push --quiet --set-upstream origin <branch>`: the base branch at Start Building, the spec branch after each task done |
| Pull request | `gh pr create --head mel/<slug> --title <spec> --body <reports>`; the URL it prints gives the number |
| Checks | `gh pr view N --json state,statusCheckRollup` (check runs: `conclusion`; status contexts: `state`). Not only the repo's own: apps on the account add checks too (seen: Devin Review) |
| Merge | `gh pr merge N --squash --delete-branch [--auto]`; gh then checks out the default branch and pulls |

## Codex: a task's tests (OQ #55)

Codex writes a task's tests before it is built when Settings › Agents › Tests says so (`Codex` adapter, verified on codex-cli 0.172.0; fixtures `codex-0.172.0-tests-run.jsonl`, `codex-0.172.0-unknown-model.jsonl`):

```
codex exec --json --skip-git-repo-check -s workspace-write \
  --disable plugins --disable hooks --disable apps --disable browser_use --disable computer_use \
  -m gpt-6.2-sol -c model_reasoning_effort="medium" --ephemeral -
```

- The prompt goes on stdin (`-`); the process starts in the project folder. `-s read-only` for any other run.
- The user's own plugins, hooks and apps stay off: with them a tiny run also called the context-mode MCP server (real run 2026-11-29). `-c mcp_servers={}` doesn't turn plugin servers off; `--disable plugins` does.
- Events: `thread.started` (`thread_id`) → `session`; `item.started` `command_execution` → step `run <command>` (the `/bin/zsh -lc` wrapper dropped), `file_change` → `write` / `edit` per path; `item.completed` `agent_message` → text, and the last one is the reply; `turn.completed` (`usage`) → usage, then done; `turn.failed` / `error` → failed. An `item.completed` of type `error` is a warning and is skipped.
- Tokens: output + input − cached input. A tiny tests run read 133k input tokens, 106k from the cache (27.7k counted): Codex's own prompt and tools are large.
- Auth: `codex login status` writes to stderr: `Logged in using ChatGPT` is ready; an API key counts as signed out (Mel never bills an API). Login opens Terminal with `codex login`. The environment is an allowlist (no `OPENAI_API_KEY`).
- Models offered: GPT-6.2-Sol (default) and GPT-6.2-Astra (`codex debug models`).

Claude Code writes the tests with the same prompt when it is chosen (Settings › Agents › Models › Tests, Sonnet by default): a build-shaped run (`Read,Glob,Grep,Edit,Write,Bash`) writing anywhere in the project except earlier tasks' locked tests, allowed only the task's check (`sh specs/<slug>/.mel/checks/task-N.sh`), no session kept. The prompt says to run the check once: the tests must load and compile and fail only because the task isn't built. Without it a test that can't load (a GDScript class named like an engine class, a Kotlin helper that returns nothing) was locked, and the build run could only stop (Kingdom and Dynasty tasks 5 and 7, 2026-11-29). Codex runs commands in its `workspace-write` sandbox anyway; the prompt is the same.

Either way Mel then keeps only test files (`Acceptance.isTestPath`), puts anything else aside as a stash, checks that a test names every test item (`3a`), commits them (`test: task N tests`, trailer `Mel-Tests: <slug>/N`) and locks them: the build run gets `--disallowedTools Edit(//<project>/<file>) Write(//<project>/<file>)` for every locked test (a deny wins over the allow rules), and the check fails when one changed since the tests' commit.

## Later: Codex for other runs

The rest of Codex stays post-MVP (OQ #7). When added, it is a `CodexAdapter` (verify flags then):

```
codex exec --json --sandbox read-only --skip-git-repo-check -C <project folder> \
  [--output-schema <schema file>] [resume <session_id>] -
```

Events: `thread.started` → `sessionStarted`; agent message items → `textDelta` (whole messages, chunkier live preview); `turn.completed` / `turn.failed` / `error` → `finished` / `failed`. Auth: `codex login status`, login `codex login`.

The UI then gains back what the canvas shows: the Codex chip on Start, Default agent in Settings › Specs, "Continue with the other agent" on the stopped banner (continue prompt with the partial file, no cross-agent session resume), and "Use Codex instead" on Ready.
