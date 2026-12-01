# Roadmap

Mel was built in waves by three parallel Claude Code agents (core, platform, ui) and an orchestrator. That setup was retired on 2026-11-26; work now happens in a single session on `main`. The waves below are history. Task details: [TASKS.md](TASKS.md).

## Waves

Each wave ended at a gate.

```
Wave 0  Foundation        core: Xcode project + contract stubs
                          platform: CLI verification, PATH resolver
                          ui: shared components (no model dependency)
   │ G0: main builds; contracts compile in their modules; test targets pass
   ▼
Wave 1  Parts             core: models, reducer, parser, storage, prompts
                          platform: adapter, runner, system actions
                          ui: every screen on preview data
   │ G1: all three merged; unit tests green; every screen has previews
   ▼
Wave 2  Wiring            core: SpecSession end to end with AgentRunning
                          platform: notifications, detection in AppState, release script draft
                          ui: views bound to AppState / SpecSession
   │ G2: idea → 4 approved files with the fake claude script; stop + resume works
   ▼
Wave 3  Ship              core: end-to-end tests
                          platform: signing, notarization, DMG, clean-install test
                          ui: accessibility pass
   │ G3: notarized DMG installs and runs a real spec on a clean account
   ▼
 MVP
```

## Wave 0 · Foundation

| Agent | Tasks | Done when |
|---|---|---|
| core | 0.1 Xcode project; contract stubs from [agents/CONTRACTS.md](../agents/CONTRACTS.md) for every agent's types so all code compiles from day one | `xcodebuild … build test` passes on `agent/core` |
| platform | 1.1 verify open CLI points; 1.2 login-shell PATH resolver (pure Foundation, type-checked with `swiftc`) | Findings in `docs/research/CLAUDE-CODE-CLI.md`; new fixtures recorded |
| ui | Shared components: status badge, stepper, grouped row, radio row, callout, key hint (type-checked with `swiftc`, no model types) | Components compile standalone |

Merge order: core first (creates the project), then platform and ui rebase and merge.

**0.1b Modules (core, after platform's merge, before ui's):** move everything below the UI into the local package `MelKit` (`MelSpec`, `MelStorage`, `MelAgent`, `MelSystem`) per CONTRACTS.md › Layers and dependencies. Done when `main` builds and every test target runs from the `Mel` scheme. Then ui rebases and merges, and G0 is checked.

## Wave 1 · Parts

| Agent | Tasks |
|---|---|
| core | 2.1 models + reducer · 2.2 Markdown parser · 2.3 storage · 2.4 file watcher · 2.5 library · 4.1 prompt files |
| platform | 1.3 Claude Code adapter · 1.4 AgentRunner · 1.5 opt-in real integration test · System actions (Terminal, Finder, pasteboard, Git) |
| ui | 0.2 app shell · 3.1–3.10 every screen with `#Preview`s for each state, on preview data |

## Wave 2 · Wiring

| Agent | Tasks |
|---|---|
| core | 4.2 discovery loop · 4.3 drafting · 4.4 review actions · 4.5 recovery · 4.8 one run at a time |
| platform | 4.7 notifications · agent detection exposed through `AppState` · 4.6 handoff actions · first draft of `scripts/release.sh` |
| ui | Bind every screen to `AppState` / `SpecSession`; keyboard shortcuts; state restoration UI |

## Wave 3 · Ship

| Agent | Tasks |
|---|---|
| core | 5.1 end-to-end tests with the fake `claude` script |
| platform | 5.3 signing, notarization, DMG · 5.4 clean-install test |
| ui | 5.2 accessibility pass, Dark Mode, Reduce Motion, Increase Contrast |

## Wave 4 · Phased discovery (before MVP)

Found in the v0.1 install test (2026-11-23): Discovery asked 21 questions in no clear order, grew its topic list from 8 to 18, and never asked about the user experience. The user decided: do this **before** calling the MVP done; UX goes into DESIGN.md as a new section 1.

Decisions (already in the docs): REQUIREMENTS 4.1, 4.7, 4.12–4.14 · SPEC-FORMAT DESIGN.md now has 7 sections, `1. User experience` first · AGENT-INTEGRATION Discovery turn · CONTRACTS `Answer.text`, `CoverageItem.phase`, empty `options` = open question.

| Agent | Tasks |
|---|---|
| core | Model: `Answer.text`, `CoverageItem.phase` (decode old state.json without `phase` as `.product`). `DiscoveryTurn` JSON: `phase` per coverage item, `options` may be empty for an open question. Prompts: discovery.md phase by phase in file order, open question first in each phase, new topics only in the current or a later phase, UX questions in the Design phase when there is a UI; design.md writes `## 1. User experience` from those answers (7 sections, progress count 7). `answersText` renders free-text answers. Tests. |
| ui | Discovery: open question card (multi-line text field, Continue ↩, Skip → `.agentDecides`); keys 1–4 only for option questions. Inspector: coverage grouped by phase with per-phase counts. Previews for both. Verify the toolbar status padding/truncation (8dddc94) in the running Debug build (`com.kaanf.mel.debug`; never script the GUI while /Applications/Mel.app runs). |
| platform | Record one real Discovery run with the new prompt as a fixture (`claude-<version>-discovery-open.jsonl`) and add a parse test. |
| orchestrator | Merge core first (model + prompts), then ui. Then cut v0.1.1… or v0.2 with the toolbar fixes + phased discovery: `TEAM_ID=SGWP227GBQ NOTARY_PROFILE=mel-notary scripts/release.sh`, tag, `gh release create --prerelease`. User re-tests one real spec; then G3 is done. |

Gate G4: a real spec where Discovery goes Product → Requirements → Design → Tasks, each phase opens with an open question, and DESIGN.md starts with `## 1. User experience`.

## Wave 5 · In-app updates with Sparkle (before v0.2)

The user wants "Check for Updates…" with a full in-place update (decided 2026-11-23: Sparkle 2, the one approved dependency). It ships in v0.2 so that v0.2 is the last manual DMG install. Docs: REQUIREMENTS 9.8–9.9, TASKS 5.5, DESIGN › Distribution + Security, UI › Settings › Updates group, CONTRACTS (Sparkle only in `App/`).

| Agent | Tasks (in this order) |
|---|---|
| platform | 1. Generate the EdDSA key pair with Sparkle's `generate_keys` (login Keychain), export a backup file for the user to store, send the public key to the orchestrator. 2. After core's merge: `release.sh` passes `CURRENT_PROJECT_VERSION=$(git rev-list --count HEAD)` to the archive, and after the DMG is notarized runs `sign_update` and writes `appcast.xml` at the repo root (one item: version, build, DMG URL `https://github.com/kaanf/mel/releases/download/v<version>/Mel-<version>.dmg`, length, `sparkle:edSignature`, `minimumSystemVersion` 26.0). 3. After ui's merge: an end-to-end update test on this Mac with two local Release builds (build N installed in a throwaway folder, never /Applications; build N+1 DMG + appcast served from `python3 -m http.server`, feed overridden through the `SUFeedURL` default of the debug/test bundle only), proving download → signature check → replace → relaunch. Note it in `docs/research/`. |
| core | Add the Sparkle package to the `Mel` app target (exact version: the newest 2.x released at least two weeks ago). Info.plist: `SUFeedURL`, `SUPublicEDKey` (from platform), `SUEnableAutomaticChecks` = YES. `MARKETING_VERSION` 0.2. Update `MarkdownParserTests` counts for 9.8–9.9 and 5.5 (criteria 71, tasks 42). Only core edits project settings. |
| ui | `App/Updater.swift`: wraps `SPUStandardUpdaterController`, exposes `canCheckForUpdates`, `automaticallyChecksForUpdates`, `checkForUpdates()`. App menu "Check for Updates…" after About (`CommandGroup(after: .appInfo)`). Settings › Updates group (UI.md) built from plain values/closures, `#Preview`s. Then the pending toolbar check once /Applications/Mel.app is closed. |
| orchestrator | Merge core, then ui, then platform. Cut v0.2: `release.sh`, `gh release create v0.2 --prerelease` with the DMG, commit + push `appcast.xml`. User installs v0.2 by hand one last time; the next release proves the in-app update. |

Gate G5: a local Release build updates itself from a localhost feed to a higher build, and v0.2's `appcast.xml` is live on `main`.

## Wave 6 · v2 parts (target: [V2.md](V2.md))

core step 0 runs now, alongside the v0.2.1 icon. The rest starts after v0.2.1 ships, in parallel.

| Agent | Tasks |
|---|---|
| core | **0. Contract v2 stubs** (first, alone): models for size, the new `DocKind`s (product, requirements, experience, architecture, tasks, spec), statuses (`edited`, `stale`), question round, open questions, decisions, project/spec folders, analyze result, impact result, attachments; `AppState`/`SpecSession` v2 signatures with `preview(…)` factories. Push stubs, write the diff in your status; the orchestrator updates CONTRACTS.md and merges before ui and platform build on it. **Then:** reducer for the v2 pipeline (sizes, analyze, edited/stale, revise), parser for V2.md §6 formats, `SpecStore` layout (§3, approved snapshots, DECISIONS.md, project library scan), prompts (project context, one-shot intake, each file with step markers and round-2 trailer, revise, analyze, impact), per-task prompt files. Rewrite SPEC-FORMAT.md from V2.md §6. Tests. |
| platform | Fixtures from real `claude` runs for every new JSON shape (project context, intake, analyze, impact) and for a draft with step markers + trailer; check that the Read tool opens attachments (text, images) under current flags; `~/Developer` repo scan; Git commit with the new pathspecs (`specs/<slug>/` minus `.mel/`, plus `.mel/project/`). Update AGENT-INTEGRATION.md. |
| ui | `Theme.swift` tokens taken from `docs/design/v2/*.dc.html`; light-only appearance; every screen A1–C4 as a view, pixel-exact inside a real window, minus V2.md §2; `#Preview`s for every state drawn in the mock (from fixtures on core's stubs). |
| orchestrator | Merge core step 0 → update CONTRACTS.md → tell ui and platform to rebase. Merge core, platform, ui. Update REQUIREMENTS.md and UI.md from V2.md. |

Gate G6: all three merged; tests green; every v2 screen has previews; side-by-side check of each preview against its `.dc.html` at the same size.

## Wave 7 · v2 wiring and v0.3

| Agent | Tasks |
|---|---|
| core | `SpecSession`/`AppState` v2 end to end against `AgentRunning`; end-to-end tests with the fake script for Quick fix, Feature and Product (incl. round 2, analyze fix, refine, stop + resume). |
| ui | Wire every screen to the session; keyboard shortcuts as drawn (↩, ⌘↩, 1–4, ⌘N). |
| platform | Real-run check on this Mac (Debug build only): a Feature spec on an existing repo and a Product spec from an idea, start to handoff. Notes in `docs/research/`. |
| orchestrator | Merge core → ui → platform. Cut v0.3 (`release.sh`, release notes from CHANGELOG, `gh release create v0.3 --latest`, push `appcast.xml`); v0.2.x installs update in-app. |

Gate G7: v0.3 updates in-app from v0.2.1; the user runs one Feature and one Product spec end to end.

## Wave 8 · Simplified flow and token budget (target: [V2.md](V2.md) §0)

Single session on `main`. Steps 8.1–8.2 also help the current flow and can ship as v0.4.x. 8.3 onward ships once as **v0.5**, with no half flow. Open questions #26–#30 are settled before the step that needs them.

| Step | Work |
|---|---|
| **8.1 Patch engine** | `revise.md` → reply `{"edits":[{"old","new"}]}`; `MelSpec` applies them (pure, tested: exact match once, else unplaced). Refine, open questions, round 2 and analyze fixes use it. Unplaced → offer whole-file rewrite (OQ #25). Re-record fixtures for the new reply. |
| **8.2 Token readout** | Read `usage` from each run's `result` (`MelAgent`), sum per spec and step in `state.json` (OQ #26). Show it in the current toolbar to get real numbers before 8.3. |
| **8.3 Cheaper checks** | Analyze coverage in Swift (criterion → task, Q → task, screen → criterion by ID); the agent only looks for contradictions, with a short JSON reply. Removing a story: Swift finds its IDs in later files, a patch run removes the prose. |
| **8.4 Board core** | `MelSpec`, pure and tested, next to the lane pipeline: `Board.swift` (no `review`/`approve`; `nextStep` = draft → cards → one change run for the answers → next file, or "Write it now"; check after the last file; halt, resume, edit), one `Card` model for intake questions, round 2, open questions and check issues with free answers, `Change` (a patch across files, `change.md`), `Story.move` (scope as a direct edit of the tag line and the MVP line). |
| **8.5 Session and screens** | `SpecSession` runs the board (`nextStep` loop, Tell Mel = one change run, Update, Remove with Restore, unplaced → Rewrite, project context in the background); `Pipeline.swift`, the lane stages and the `revise`/`impact` prompts go. V2-0 Start (+0b), V2-1 New (local size guess, OQ #27), V2-2 Board (+4, 5, 7, 8, 9), V2-3 Ready (Build with Claude Code, OQ #28), V2-6 Settings › Specs. Sidebar groups Needs you / Building / Done. Retire the A1–C3 views. Pixel-exact, `#Preview` per state. |
| **8.6 Docs** | REQUIREMENTS, UI, DESIGN, SPEC-FORMAT, AGENT-INTEGRATION from V2.md §0. Invariant wording (OQ #29) in CLAUDE.md and DESIGN.md. |
| **8.7 Ship** | End-to-end tests with the fake script (Quick fix, Feature, Product: gating, Tell Mel, remove, unplaced → rewrite, stop + resume). Real run on this Mac, token total compared with v0.4. Cut v0.5. |

Gate G8: a Product spec uses fewer tokens than the same spec on v0.4; a Tell Mel change and a Remove run without rewriting a whole file; v0.5 updates in-app from v0.4.

## Wave 9 · Mel runs the tasks (target: V2-17 to V2-23, OQ #39–43)

Mel runs each Build task with the user's Claude Code instead of handing out prompts, and turns what happens into plain language. Token rule (OQ #42): a task run in Mel costs no more than the same prompt pasted into Claude Code. Each step ships on its own.

| Step | Work |
|---|---|
| **9.1 Run one task** | `MelAgent`: a build run with tools limited to the task (`Changes` folders, `Verify`, `git commit`), no `--model`, a `--max-turns` ceiling; stream its tool events. `MelSpec`: the build prompt (Copy prompt + when to ask + the report's JSON shape) and the report parser (works, decisions with why and instead, not done, refused). `MelSystem`: the spec branch at Start Building, the clean-tree check (commit / stash), Keep or Undo after Stop. Session: Run, one task at a time, progress lines from tool events (Swift, no tokens), Check it on its own, the report on the card, decisions added to DECISIONS.md, Change… → Tell Mel with the task chip, tokens per task. Views: V2-17, V2-19, V2-20, V2-21; tasks that can't run yet disabled with the reason. Copy prompt stays as a fallback. Fixtures: a recorded build run. |
| **9.2 Questions** | The agent stops with a question block (only for what users see or what is hard to undo); Mel shows it as a card in Mel's column (V2-18), the answer goes to DECISIONS.md and the spec, and the same session resumes. |
| **9.3 Run the rest and merge** ✓ | Run the rest: the open tasks one after another, stopping at a question, a failed check or Stop. When every task is done: Merge into main / Open a pull request (V2-22); a conflict (V2-23): Let Claude Code resolve it or Open in Terminal. |
| **9.3b GitHub (OQ #44)** ✓ | Drawn on the canvas first: connect (no `gh` / signed out / signed in), pick an existing repo, connect a new product to a repo the user already opened, create one from Mel, and the Built state with the pull request. `MelSystem`: `GitHub` over `gh` (`auth status`, `repo list --json`, `repo clone`, `repo create --source . --push`, `pr create`, `pr merge`), verified against recorded outputs. Session: push `mel/<slug>` after each task's commit; Built opens the PR and Merge merges it. No `gh`: 9.3's local Merge. |
| **9.4 Ship** ✓ | End-to-end tests with the fake script (run, question, failed check → fix, stop → keep / undo, merge, conflict). Real run on this Mac: one task in Mel against the same task pasted into Claude Code. Release. |

Gate G9: a task run in Mel uses no more than 10% more tokens than the same prompt pasted into Claude Code (measured 2026-11-27: 57% fewer); the user reads what was built and decided without opening a terminal; nothing reaches main without Merge.

Later (OQ #43): tasks of one step at the same time, each in its own worktree.

## Wave 10 · Spec upgrades, Tell Mel panel, questions (target: V2-24 to V2-35, OQ #45–48)

Drawn 2026-11-28 (FLOW.md › "V2 · Tell Mel panel and questions", "V2 · Spec upgrades"). Starts after 9.3 and 9.4.

| Step | Work |
|---|---|
| **10.1 Questions** ✓ | Intake card (3-step bar, numbered answers with keycaps, Likely, answered ones stacked with Change) and decision cards grouped by file under a progress bar, one open at a time, contradictions as source tiles (V2-28, V2-29). UI only. |
| **10.2 Tell Mel panel** ✓ | Mel's column 380 px with the Tell Mel bar (⌘K) and result line; the 680 px panel: compose (Where chips, attachments as cards, starters), working (4 steps from stream events), review (before / after per patch, Undo this, Undo all), unplaced (V2-24 to V2-27). Board and Build. |
| **10.3 Spec format** ✓ | Criteria as WHEN … THEN … (prompts, Formatted labels, coverage parser); Technical change as a 4th size (ARCHITECTURE → REQUIREMENTS → TASKS → Analyze); bug fix SPEC.md (now, should, must not change, check) (V2-1, V2-31, V2-32). |
| **10.4 Models for each step** ✓ | Settings › Agents › Models: Questions and cards, PRODUCT / REQUIREMENTS / EXPERIENCE, ARCHITECTURE, TASKS, Analyze and checks, Tell Mel changes, plus Building (kept). |
| **10.5 Project spec** ✓ | `specs/current/` from the context scan; delta tags; "Changes how it works today" card; Update the project spec after the last task, merged by id in Swift; `specs/done/<date>-<slug>/`; Settings › Specs row (V2-31, V2-34, V2-6). |
| **10.6 Split suggestion** ✓ | On New, as drawn: Swift reads the idea as two features (two sentences or clauses joined by ", and", each at least 5 words; no run): Split into 2 specs / Keep as one; the second waits under Needs you (V2-30). |
| **10.7 Diagrams** ✓ | Mermaid flowchart subset drawn in Swift (OQ #46) (V2-33). |
| **10.8 Send tasks** ✓ | GitHub Issues through `gh` and Linear (Keychain key): one issue per task, criteria as a checklist, phases as milestones, label, already-sent tasks skipped, numbers saved in TASKS.md (V2-35). |
| **10.9 Ship** ✓ | Tests, real runs, release. |

## Wave 11 · Calmer Build (target: V2-36 to V2-40, GH-4/5, OQ #52)

Drawn 2026-11-28 (FLOW.md › "V2 · Build, calmer and visual"). One Build component; every state is a scene of V2-36. The Git rules of Wave 9 stay. Each step ships on its own.

| Step | Work |
|---|---|
| **11.1 Remove Copy prompt** ✓ | Delete the copy-prompt Build: Copy prompt, Check it, Mark done without the check, Copy fix prompt, Prompt changed · Copy again, the Build Tell Mel cards, and their session and `MelSpec` code. |
| **11.2 Layout and running** ✓ | Sidebar 244 pt, toolbar (one primary button: Building… / Build the rest; info popover: branch, tokens, what Claude Code may do). "N of M things work" from the plan's criteria (Swift, by id). Steps as a timeline: the open step a tray of part rows (done, next, waiting), others one line. The running card: 4 steps from tool events, the part's criteria (ticked together when Verify passes), elapsed time, Details, Stop. Mel's column: Up next, How Mel builds, Tell Mel. Scenes question, allow, failed, stopped and dirty in the new layout (V2-18, V2-39, V2-40, V2-21, V2-20). |
| **11.3 Status line and report** ✓ | Build prompt: one plain status line at the start of each step, parsed from the stream; the report's decisions carry up to 3 options. The report card (V2-37): Works now as criteria cards (sentence, WHEN/THEN, id, Passed), Chosen for you chips (another chip fills Tell Mel; Send builds only that part again, a new commit), Not yet, the saved line with Reopen and Details. Fixtures re-recorded. |
| **11.4 Showcase and merge** ✓ | V2-38: criteria grouped by `specs/current/` area, the choices, Before you merge → V2-34, Later → V2-10, Merge into main / Open a pull request, conflict (V2-23). With a GitHub repo the merge card is the pull request: checks running, ready, failed with Let Claude Code fix it, merged (GH-4, GH-5). |
| **11.5 Ship** ✓ | New color tokens with Dark values, previews for every scene, tests, a real run, release. |

Gate G11: building costs no more than 3% over Wave 9's measured runs; nothing reaches main without Merge.

Later (OQ #52): a macOS notification when a part is ready or Mel needs you.

## Wave 12 · Project spec and feature specs (target: [V3.md](V3.md), OQ #56–61)

Chosen 2026-12-01: a new idea writes the project spec once, then one feature spec at a time. OQ #56–62 decided the same day. Each step ships on its own.

| Step | Work |
|---|---|
| **12.0 Design** ✓ | The new screens and states on the canvas: New project, the project spec on the board, FEATURES.md as a list (reorder, add, remove), Next feature, Done updating the project spec, the sidebar with the project and its features. |
| **12.1 Project spec on disk** ✓ | `specs/project/` (PRODUCT, ARCHITECTURE, EXPERIENCE, DECISIONS, FEATURES) in `MelStorage`; FEATURES.md parser and writer in `MelSpec` (SPEC-FORMAT.md); the scan writes `specs/project/` in place of `.mel/project/`; every prompt's `{{project}}` reads it. |
| **12.2 New project** ✓ | The New product size becomes New project: intake, then PRODUCT → ARCHITECTURE → EXPERIENCE → FEATURES (new `features.md` prompt); the feature list on the board, edited in Swift. |
| **12.3 Feature specs** ✓ | Next feature opens a spec from a FEATURES.md entry: short intake, REQUIREMENTS → ARCHITECTURE (patches) → TASKS → Check; prompts read the project spec, not the earlier specs. |
| **12.4 Done** ✓ | On the last task merged: `specs/current/` deltas, ARCHITECTURE patches, kept decisions and the FEATURES.md state in one commit, with Undo; no run. |
| **12.6 Ship** | Tests, a real New project run, release. |

Gate G12: a new product's spec tokens (project spec + first feature) no more than Kingdom and Dynasty's per feature; nothing written to `specs/project/` without a user action or a Done.

## Status (2026-12-01)

**Latest release:** v0.22 · 2026-11-30 · build 589 · https://github.com/kaanf/mel/releases/tag/v0.22

**On `main`, not released:**

- Wave 12 ([V3.md](V3.md), OQ #56–62, canvas V3-0 to V3-3): 12.1 to 12.4 done. The scan writes `specs/project/` and every prompt reads it; New project writes it as a spec (PRODUCT → ARCHITECTURE → EXPERIENCE → FEATURES, no check), its list is edited on the board, Plan opens the next feature's own spec (its entry only in `{{project}}`, ARCHITECTURE as patches; FEATURES.md → Writing, then Building), and a merged feature updates the project spec in Swift (V3-3: `specs/current/`, ARCHITECTURE patches, ticked decisions, FEATURES.md → Done; one commit, Undo). 12.6: a real run (MEASUREMENTS.md, 2026-12-01) wrote the project spec and the first feature's spec (146k), then stopped at task 2 (one shared test file, locked; fixed) and showed Done running before the merge (fixed). Next: the real run again to the merge and Done, then release. Not run for real yet: the scan prompt without `read` / `sources`, and `features.md`, `project-architecture.md`, `project-experience.md`, `feature-architecture.md`. Not built: New feature later (a Feature on New added to FEATURES.md), a Technical change's ARCHITECTURE as patches; a FEATURES.md state change is dropped while the project spec is busy or not ready; the V3-3 ticks start all on (Swift can't tell a lasting decision).

**Open follow-ups:**

- v0.17 not yet seen in a real run: Ask Mel (OQ #54); tests written before each task by Claude Code or Codex, Your turn (OQ #55), and Codex's real token use; Mel's own edits told as edits (OQ #36). Kingdom and Dynasty's task 2 (Godot client) is ready to run again: GUT is set up.
- Deeper Discovery (OQ #53, v0.16) not yet seen in a real run: re-create Kingdom and Dynasty and check the questions.
- `AppState.swift` is 614 lines, over the 400 the refactor set for `Mel/Session`; the plan (R10) split only `SpecSession`. Splitting it too is undecided.
- `CheckTests.passesOnExitZeroAndKeepsTheOutputsEnd` failed once in the full suite under load (passes alone).
- A file / folder merge conflict: after an undone resolve run, git's `~HEAD` copies stay untracked and block Merge into main.
- DECISIONS.md changes written while building aren't committed.
- A failed check has only "Let Claude Code fix it": after a fix by hand, a Check again (Swift runs the check, no agent run) is missing (Kingdom and Dynasty task 12).
- Board / Ready lag on a large spec: the parse-once fix (2026-11-27) was never profiled in the app.
- Prompt changes not re-recorded with a real run: the report's one work per criterion and user-facing decisions only, the conflict run's Edit / Write and separate git commands (11.5), tasks.md `Changes:` and phases, the `.gitignore` / unstage rule, a new package's whole folder and lockfile, "make the edit, Mel asks".
- Not yet seen in a real run: the Allow card for a file outside the task's folders (task 9 of Kingdom and Dynasty), Allow Once / Deny on the banner, a build question (V2-18 is covered only by fake runs).
- `FileWatcherTests.ownWriteEqualToTheFileDoesNotHideALaterEdit` and `EndToEndTests.productOnTheBoard` (no `task-02.md`) each failed once under load (pass alone).

## Risks

| Risk | Mitigation |
|---|---|
| Merge conflicts in `project.pbxproj` | Synchronized folders: adding files never touches the project file. Only core edits project settings. |
| Claude Code CLI behaves differently than documented | platform verifies in Wave 0 before anyone depends on it; fixtures drive tests. |
| Long discovery (no question limit) | Prompt rules in AGENT-INTEGRATION.md; check with real runs in Wave 2. |
| Apple Developer account missing | Needed only in Wave 3 (OPEN-QUESTIONS #16). |
