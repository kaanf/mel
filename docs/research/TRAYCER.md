# Traycer and Mel, side by side

2026-11-28. Traycer at `traycerai/traycer` `9981ee6` (MIT), Mel at `891b206` (v0.13.1 + 1).
A proposal: nothing here is decided, and no wave is added to the roadmap yet.

## 1. What was read

| Source | What it holds | Limits |
| --- | --- | --- |
| `traycerai/traycer` | Clients (React GUI, Electron shell, CLI, mobile), the client⇄host protocol, the public docs (`mintlify/`) | The **Host** (runs the agents) and the planning **skills** (`traycer-epic-brief`, `traycer-execute` …) are not in the repo. How they prompt today is not public. |
| `mintlify/extension/` | Docs of the retired IDE extension (Plan, Phases, Review, Epic, Verification, YOLO) | Retired 2026-10-31; the closest thing to Mel they ever shipped |
| A public prompt collection (`x1xhlol/system-prompts-…`, "Traycer AI") | The extension's plan and phase prompts and tool lists, August 2025 | Third-party copy, a year old; used only for the phase-sizing rules |
| Mel | `SpecSession`, `AppState`, `BuildView`, `MelKit`, ROADMAP status | Read in full: `SpecSession`'s state, runs, board, build, GitHub and disk parts; the rest by outline and counts |

Size, for scale: Traycer has 13,916 files (4,813 under `gui-app/src/components` alone). Mel is 120 Swift files, 22.9k lines with tests.

## 2. Two different products now

Traycer began where Mel is: turn a request into a plan, hand it to a coding agent, verify the result. In 2026 it became a general workspace for agents: a Task holds chats with 20+ agents, terminals, browser tabs, a diff, pull requests and artifacts, synced to a cloud and shared with a team. Planning is now a set of skills the user picks by hand (`$traycer-tech-plan …`); their docs say outright that it is not a pipeline and a skipped step fails nothing.

Mel is the opposite bet: one fixed path from idea to merged pull request, with Swift doing whatever needs no model.

So the useful comparison is not "what Traycer has" but "which of its answers fit Mel's two rules (say anything, token budget) and the simplicity rule".

## 3. Same problem, two answers

| Problem | Traycer | Mel | Who is ahead |
| --- | --- | --- | --- |
| Container | Task (`epic`) with workspace folders | Spec in `specs/<slug>/` of one project | Even |
| Plan documents | A free tree of artifacts: spec, ticket, story, review, HTML, canvas, file. Each a folder with `index.md` + frontmatter (`kind`, `status`) | 1–5 fixed files by size, plus `DECISIONS.md` and `specs/current/` | Mel for reading and tokens; Traycer for freedom |
| Work items | One ticket file each, status `0/1/2` in the file, dependencies | Tasks inside `TASKS.md` (`Changes`, `Verify`, `Parallel with`); state in `.mel/state.json` | Mel's are checkable; Traycer's status is readable by any agent |
| Asking the user | Question card in place of the composer: single, multiple, free text, pager, Skip; fork to try another answer | Intake at once, cards with options and "Likely", "Write it now", agent decides | Even; Mel batches answers into one change run |
| Order of work | The user runs skills in order | `Spec.nextStep` in Swift | Mel |
| Changing a written plan | Comment threads anchored to a passage; "address the open comments"; a skill carries a requirement change through product → tech → tickets | Tell Mel → `Patch`; edit banner Update / Keep; `StoryRemoval` in Swift | Mel on cost; Traycer on **pointing at the passage** |
| Finding holes | `traycer-artifact-critique` (a model run) | Coverage by ID in Swift + one run for contradictions | Mel |
| Building | `traycer-execute`: batches by dependency, one child agent per ticket in its own worktree, reviews each batch against the plan, fix-up tickets, stops on product drift | Run / Run the rest: one task at a time on `mel/<slug>`, `Verify` command, `Mel-Task:` commit | Traycer on parallelism and review; Mel on proof (a real command, a real commit) |
| Is it what was planned? | Extension: a model compares the implementation with the plan; comments by severity (Critical / Major / Minor / Outdated); fix one, selected or all; Re-verify or Fresh | Only the `Verify` command and the run's own report | **Traycer** |
| Seeing the changes | Git Diff panel (split / unified, edit in place), per-turn Changes card | Nothing in Mel; the report lists what works | **Traycer** |
| Undo | Per turn and per agent, from checkpoints | Tell Mel Undo; a stopped task's stash | Traycer |
| File history | Versions per artifact, labeled by source, restore as a new version, deleted artifacts | One snapshot (`.mel/approved/`) | **Traycer** |
| Permissions | Four modes, a judge model, rules (trust / always / ask / never), a repo file that can only restrict, a log of the last 200 decisions | `BuildAccess` from the task's `Changes`, `PermissionServer` asks, once / task / project, "run anything" per project | Mel's scope is tighter by design; Traycer has the **log** |
| Pull requests | Panel: checks, reviews, "Fix in chat" for a failing check or a review comment | One PR per spec, checks polled, merge. "Let Claude Code fix it" was cut | **Traycer** |
| Usage limit | Routing plan: another account, an equivalent model, wait for the reset and retry, notify | "Try again when it resets"; `resetsAt` is parsed but not shown (`SpecSession.swift:396`) | **Traycer** |
| Diagrams and screens | Mermaid (all types), `wireframe` HTML blocks, canvases | Own `Flowchart` (flowchart / graph only), `ExperienceFlow` from the states table | Traycer; Mel's costs no dependency |
| Token cost shown | A usage control | Tokens per step and per task | Mel |
| Team | Cloud sync, roles, live co-editing, mobile | The files are in git | Out of scope for Mel |
| Agents | 20+ | Claude Code | Out of scope (Codex is post-MVP) |

What Mel should not copy: the cloud, hosts, terminals, browser, agent-to-agent, debates, canvases, custom workflows. Each is a product of its own and none makes a spec better.

## 4. Mel's code

### What holds up

- The layers are real: `MelSpec` is pure and holds most of the rules (`Board`, `Build`, `Patch`, `StoryRemoval`, `Analysis`), with 300 tests and recorded fixtures.
- Functions are short and commented with the reason. Only 7 functions in `SpecSession` are over 35 lines.
- `SpecStore` is the one writer; writes are ordered through one `io` chain.

The mess is not in the small. It is in two files that hold everything and in state kept as loose flags.

### Findings

| # | Where | What | Why it hurts |
| --- | --- | --- | --- |
| C1 | `Mel/Session/SpecSession.swift` | 1,839 lines, 114 functions, about 35 observed fields, 17 sections: intake, runs, edits, board, changes, plan, checks, build, GitHub, Run in Mel, project spec, send tasks, merge, attachments, handoff, prompt text, decisions, disk | Every feature since Wave 8 landed here. Nothing can be read or tested alone |
| C2 | `SpecSession.swift:19–62, 76–86` | What Mel is doing is spread over `isRunning`, `runningTask`, `tellingTask`, `telling`, `rewriting`, `draftKind`, `isMerging`, `isResolving`, `runsRest`, `checking`. Which pairs may be true together lives in `guard`s (`:264`, `:731`, `:1117`, `:1258`) | New states need new guards everywhere. `received` (`:238`) decides what a text delta is from `draftKind == nil && telling != nil` |
| C3 | `SpecSession.swift:262–335` | `run(…)` takes 7 parameters and serves three kinds of run; the build case is a tuple force-unwrapped inside the loop (`build!`, `:288`) | One switch mixes conversation, quick and build rules |
| C4 | `SpecSession.swift`, 45 × `lastError =` | One string for every failure: draft, git, push (also `pushError`), check script, permission save | The view can't put an error next to its cause. Two shipped bugs were this: Start Building's error dropped, Tell Mel's error at the bottom of the steps |
| C5 | `SpecSession.swift`, 60 × `persist()` | Called by hand after each change to `spec` | One missed call loses state on quit; the count grows with every feature |
| C6 | `SpecSession.swift`, 15 × `spec.runs?[n]?.… =` | The session edits a task's run directly, next to `spec.started / finished / reopen` that do it in `MelSpec` | Two styles; the direct edits skip the tested reducer |
| C7 | `SpecSession.swift:1260`, `:1307–1308`, `:345`, `:1315`; `writeAgentsMD` | On the main actor: `Git.isRepository` (starts a process and waits), the check script and AGENTS.md writes, `ProjectStore.readAllowed` on every ask | Breaks "keep the main actor free"; a slow disk or git freezes the window |
| C8 | 23 × `Task.detached { Git.… }.value` | Every call site copies `folder`, `branch`, `excluded` into locals first, then wraps | `Git` and `GitHubCLI` should be `async` themselves |
| C9 | `weak var app`, 20 × `app?.` | The session reaches into `AppState` for the runner, models, notify, check, GitHub CLI, allow rules, rename, and sets `app.runningSpecID` itself | A hidden two-way dependency; a nil `app` silently does nothing |
| C10 | `MelKit/Sources/MelSpec/Models.swift:3–48` | `Spec` has 28 fields, 16 optional (most only so old state files decode); plan, build, GitHub, project spec and conversation side by side | `spec.pullRequest`, `spec.base`, `spec.runs`, `spec.issues` are one thing (the build) held as four |
| C11 | `SpecSession.swift:1818` | `preview(…)` takes 21 parameters | A mirror of C2: each new flag adds one |
| C12 | `Mel/Views/Build/BuildView.swift` | One struct, 1,350 lines, 32 `some View` members, 12 `@State`, 132 reads of `session`, 23 `Task {}` | With `@Observable`, members of one struct share one body: `activity` grows by a line per agent step and the whole Build screen is evaluated again. `:882–885` maps the whole `activity` each time (200 steps → 20,000 line passes) |
| C13 | `BoardTell.swift` (734), `BoardView.swift` (660), `BoardInbox.swift` (496) | The same shape, smaller | Same cost on the board while a draft streams |
| C14 | 62 × `Task { await session.… }` in views | No shared way to show a failure | Each view decides alone; `catch {}` has shipped once |
| C15 | `docs/ROADMAP.md` › Status | 44.8 KB, about 100 paragraphs, not in date order (v0.5.1 after v0.6, v0.9 after 9.2) | CLAUDE.md makes every session read it: about 11k tokens before any work, most of it history |

### How Traycer keeps a 100× larger codebase in line

Their repo is not a model to copy (the GUI's own rules file is 507 lines; a lint run needs 9 GB). Three habits are worth taking:

1. **A component owns how it looks; a call site only places it.** Enforced by lint: a `px-3` on a `<Button>` is an error whose fix is a new size variant. Mel mostly works this way already (`DesignButton`, `AccentPill`, `StateChip`, the `.surface` modifier). What is left is small: `BuildView` spells out the same banner (fill, elevation, radius) at four call sites instead of naming it once.
2. **One seam per kind of change.** Server data only through query hooks, UI state only in stores, a command is one function called by both the palette and the button. Mel's seam for spec state should be `MelSpec` methods (C6) and one place that saves (C5).
3. **A written list of slop they keep finding** (`AGENTS.md` › "Slop the sweep keeps finding"): state no one reads, a wrapper around one call, a comment that narrates history. Cheap to keep, and it stops the same review twice.

## 5. Structure work, smallest steps

Each step keeps behavior and ends with the full suite green. Order matters: R1–R4 make the later ones mechanical.

| Step | Do | Files | Done when |
| --- | --- | --- | --- |
| R1 | Trim ROADMAP › Status to the current state (version, what is on `main` unreleased, open follow-ups); move the log to `docs/HISTORY.md` in date order | `docs/ROADMAP.md`, `CLAUDE.md` line 1 | Status under 2 KB |
| R2 | `spec` saves itself: `private(set) var spec: Spec { didSet { if spec != oldValue { save() } } }`; delete the 60 `persist()` calls | `SpecSession.swift` | No `persist()` left; `SpecStore.saveState` still coalesces writes (check its debounce first) |
| R3 | Make `Git` and `GitHubCLI` `async` (one `nonisolated` runner off the main actor); delete the 23 `Task.detached` wrappers and the local copies | `MelSystem/Git.swift`, `GitHub.swift`, callers | No `Task.detached` in `Mel/Session`; C7's `isRepository` gone with it |
| R4 | Move the remaining main-actor I/O behind `SpecStore` / `ProjectStore` (`writeCheckScript`, `writeAgentsFile`, `readAllowed` cached per run) | `MelStorage`, `SpecSession.swift` | No `FileManager` or `Data.write` in `Mel/` |
| R5 | One `Activity` enum for what the session is doing: `idle`, `intake`, `drafting(DocKind)`, `changing(request, task)`, `rewriting(DocKind)`, `checking`, `building(task)`, `resolving`, `merging`. Derive `isRunning`, `runningTask`, `telling`, `rewriting`, `tellingTask` from it first, then remove the stored ones | `SpecSession.swift`, views that read them | The guards read one value; `preview(…)` loses 6 parameters |
| R6 | Split `run(…)` into `quickRun`, `converse`, `buildRun` over one private event loop | `SpecSession.swift` | No `build!`; each caller names its kind |
| R7 | Errors by place: `enum Problem { plan(String), task(Int, String), push(String), merge(String) }` instead of `lastError` + `pushError` | `SpecSession.swift`, `BuildView`, `BoardView` | An error shows on the card or panel it belongs to |
| R8 | Every `spec.runs?[n]?…` edit becomes a `Spec` method in `MelSpec/Build.swift` (`asked`, `reported`, `stopped`, `pushed`, `spent`) with a test each | `MelSpec/Build.swift`, `SpecSession.swift` | No `spec.runs?[` in `Mel/` |
| R9 | Group `Spec`'s build fields: `struct Building { state, runs, taskCount, base, mergedInto, pullRequest, issues, projectSpec }`, decoded from the flat old keys | `MelSpec/Models.swift` | Old `state.json` fixtures still decode; one optional instead of eight |
| R10 | Cut `SpecSession` along its sections into extensions in their own files, state staying in the class: `SpecSession+Board`, `+Changes`, `+Build`, `+Run`, `+GitHub`, `+Merge`, `+ProjectSpec`, `+Send`, `+Files` | `Mel/Session/` | No file over 400 lines. Extensions first; separate objects only where the state is separable |
| R11 | Take out what is separable as its own `@Observable`: `PermissionDesk` (`asks`, `replies`, `taskAllowed`, timeout), `FileDesk` (`documents`, `saved`, `pendingSaves`, `conflict`, watcher), `PullRequestDesk` (`pullStatus`, `pushError`, `isMerging`) | `Mel/Session/` | Each has its own tests; `SpecSession` holds them |
| R12 | Replace `weak var app` with a `SessionHost` protocol of what the session needs (runner, model, notify, check, GitHub, allow rules, busy flag) | `AppState.swift`, `SpecSession.swift` | Tests pass a small fake instead of a whole `AppState` |
| R13 | `BuildView` into view structs with only what they read: `TaskCard(task, status, run)`, `RunAside(activity)`, `AskCard`, `PullRequestCard`, `ProjectSpecCard`, `BuiltBanner`, `BlockedBanner`. Summaries of `activity` (`lines`, `files`) computed in the session when a step arrives, not in the body | `Mel/Views/Build/` | Instruments: a build step re-evaluates `RunAside` only |
| R14 | Same for `BoardTell`, `BoardView`, `BoardInbox` | `Mel/Views/Board/` | No view file over 400 lines |
| R15 | One `perform` helper for view actions (`Task` + where a thrown error goes) | `Mel/Views/Components/` | No bare `catch {}` in views |
| R16 | Add a "Slop" list to CLAUDE.md from this table (flag instead of state, hand-called save, I/O on the main actor, a view member that reads everything) | `CLAUDE.md` | — |

R2–R4 and R8 are small and safe: a day. R5–R7 change the session's core and lean on `BoardSessionTests` and `EndToEndTests`. R10 is mechanical. R11–R14 are the larger part.

## 6. Features worth taking, by value for cost

"Tokens" is what the feature costs the user per use.

| # | Feature | From Traycer | Tokens | Smallest steps |
| --- | --- | --- | --- | --- |
| F1 | **Show what a task changed** | Git Diff panel, Changes card | 0 | `Git.diff(base, commit)` → `MelSpec` diff model (files, hunks) → a unified read-only view from the task card → files outside `Changes` flagged in Swift |
| F2 | **Point at a passage** | Anchored comments, Send to chat | Saves | Select text in the file reader → "Tell Mel about this" → the request carries file, section and quote → `change.md` gets the anchor → several notes collected and sent as one change run (as card answers already are) |
| F3 | **Usage limit: wait and go on** | Model routing › wait for reset | 0 | Show `resetsAt` in the stopped state → "Go on at 14:00" schedules the resume and notifies → optional per-step fallback model in Settings › Agents |
| F4 | **File history** | Version history | 0 | `SpecStore` keeps each written version in `.mel/history/<FILE>/` with its source (draft, answer, Tell Mel, your edit, outside edit, rewrite) → list with a diff to the one before (F1's view) → Restore writes a new version → cap by count |
| F5 | **Is it what the spec says?** | Verification by severity | One Sonnet run per use, on demand | Swift first: criteria the task covers vs. tests named in the report → button "Review against the spec" sends the task's diff + its criteria, reply `{findings: [{criterion, severity, what}]}` → findings on the card → "Fix" resumes the task's session with the chosen ones → Re-check sends only the open ones |
| F6 | **Fix a failed GitHub check** | Pull Requests › Fix in chat | One build run | `gh run view --log-failed` → card with the last lines → "Fix it" runs a fix task on the spec branch → push. Review comments the same way (`gh pr view --json reviews`) |
| F7 | **Log of what a run was allowed** | Permissions › Activity | 0 | Append each ask and its answer (rule, you, timeout) to `.mel/asks.log` → last 200 in Project Settings → "Always allow" from a row |
| F8 | **Unread marks** | Read / unread artifacts | 0 | Last-opened text hash per file → a bar on the sidebar's file row and the board tab |
| F9 | **Find anything** (⌘K) | Search and command palette | 0 | Index names, story and criterion IDs, tasks, decisions across specs → palette that opens the spec at the passage |
| F10 | **Tasks leave the project building** | `write_phases`: every phase leaves the code compiling and the tests green | Prompt only | One line in `tasks.md`; re-record the fixture |
| F11 | **Plan from what the repo already uses** | Planner rule: never assume a library, check the manifest | Prompt only | One line in `architecture.md` for Feature and Quick fix; re-record |
| F12 | Sequence diagrams | Mermaid `sequenceDiagram` (their preferred type) | 0 to draw | `Flowchart`'s sibling parser + view; `architecture.md` may use it for one flow |
| F13 | Tasks at the same time | Worktree per agent | More (a cold start per task) | A worktree per same-time task, merged back in order, conflicts to the existing resolve run. Large; needs the one-run lock (`AppState.isAgentBusy`) lifted first |
| F14 | Screens you can see | `wireframe` HTML blocks | High (HTML out) | Needs WebKit in a view, against the import rule. Open question, not a plan |

Recommended order: F1, F2, F3 (the three that fix what the first real specs ran into: no view of the changes, misplaced Tell Mel requests, a stop at the limit), then F10–F11 with the next prompt re-recording, then F4, F7, F8. F5 and F6 after the structure work, because both add states to `SpecSession` (C2). F13 and F14 need a decision first.

Open questions this raises (for `OPEN-QUESTIONS.md` if any is taken up): task status readable from the files and not only `.mel/state.json` (Traycer writes it in each ticket); whether F5 runs by itself after each task or only on a click; WebKit in views for F14.
