# UI

How the V2 screens are built. The design source is `docs/design/v2/` (read `FLOW.md` › V2 first); this file maps each drawn screen to its view and names what differs from the drawing. Live canvas: https://claude.ai/artifact/EoySYJYRhntvx3G6u19EFd

Rules for every screen:

- **Pixel-exact.** Colors, spacing, radii and type come from the `.dc.html` inline styles and live as named tokens in `Mel/Views/Theme.swift`. Views use tokens, never literals.
- **Light and Dark**, following the system, in a real macOS window (system traffic lights, corners and shadow). Light is the drawing. Dark isn't drawn: each color token carries a Dark value next to its drawn one (`Color(hex:dark:)`, `Color.ink` for neutral washes and hairlines), so no view decides anything per appearance. The mock's grey page and drawn window frame are not built.
- Every view has `#Preview`s for each state, built from `Views/Preview/PreviewData.swift`.
- A Debug build opens one fixture state with `-screen <name>` (`Views/Preview/DebugScreen.swift`): `start`, `noAgent`, `new`, `newEmpty`, `board`, `boardAsking`, `boardWaiting`, `boardWriting`, `boardStopped`, `boardUnplaced`, `boardChanged`, `boardEdited`, `ready`, `building`, `built`, `settings`, `specsSettings`.

## Window structure

```
WindowGroup (main)                         MainView
├── StartView                              no project yet, or first launch
├── NewView                                Start from an idea, before the first spec makes a project
└── NavigationSplitView
    ├── sidebar   SidebarView              project menu · Needs you / Building / Done · New · agent line
    └── detail    NewView                  nothing selected, or ⌘N
                  BoardView                the selected spec while it is planned
                  BuildView                after Start Building; ‹ Plan goes back to BoardView (V2-10)
Settings          SettingsView (tabs)      GeneralSettings · AgentSettings · SpecsSettings
```

`MainView` holds what the columns share: whether New is showing, and the file open in the board's center (the sidebar's file rows set it too).

## Screens

| Id | Drawn in | View | States |
|---|---|---|---|
| V2-0, V2-0b | V2-0-Start | `Views/Start/StartView` | agent ready, checking, not signed in, not working; no agent (install row, Check Again); no repos found |
| V2-1 | V2-1-New | `Views/New/NewView` | empty with examples; a guess with its reason; picked by the user; files attached; no project |
| V2-2 | V2-2-Board | `Views/Board/BoardView` + `BoardInbox`, `BoardPlan`, `BoardFileView`, `BoardTell` | asking (intake), cards open, waiting for answers (V2-9), file open and a change applied (V2-4), stopped (V2-5), change couldn't be placed (V2-7), Remove confirmation (V2-8), edited by hand, plan ready |
| V2-3 | V2-3-Ready | `Views/Build/BuildView` | start, midway (done, running, checking, failed, waiting), all done; Quick fix; prompt shown |
| V2-11 to V2-14 | V2-11-Build-Typing … V2-14-Build-Unplaced | `BuildView` + `Views/Board/BoardTell` (`building`) | telling Mel with a task chip, Mel changing files, change applied, unplaced (in the right panel, OQ #38) |
| V2-15, V2-16 | V2-15-Board-Roadmap, V2-16-Board-Flow | `Views/Board/BoardPlan` (`tab`) | Roadmap with phases, without phases (by priority); Flow |
| V2-17 to V2-21 | V2-17-Build-Run, V2-18-Build-Question, V2-19-Build-Report, V2-20-Build-Dirty, V2-21-Build-Stopped | `Views/Build/BuildView` (`runningInMel`, `questionCard`, `reportView`, `blockedBanner`, `lockedRun`) | a task running in Mel, a question in Mel's column (options with what they mean, Likely, Something else…; the task shows Needs you and the sidebar "Task N asks a question") (last 5 steps, files, tokens, Stop), its report under What was done, Run refused over uncommitted changes, stopped (Run again / Undo them), tasks that can't run yet with a locked Run and the reason |
| V2-10 | V2-10-Board-Plan | `Views/Board/BoardView` | the board with the plan ready, after ‹ Plan (`Spec.reopenPlan`) |
| V2-6 | V2-6-Settings-Specs | `Views/Settings/SpecsSettings` | project read, reading, not read, no project; adding a rule |
| C4 | Native-Settings-Agents | `Views/Settings/SettingsView` › `AgentSettings` | ready, not signed in, not found |
| sidebar | V2-1, V2-2, V2-3 | `Views/Main/SidebarView` | groups with rows and empty; New open; file rows; usage limit; missing project |

### Start

A 620 pt column centered in the window: logo, title, the "Your agents" line, the project list, the footnote and Start (↩). The list is the 5 most recently edited repos in `~/Developer`, then folders the user dropped, then "No code yet". A drop anywhere on the window adds a folder.

### New

One box (5 lines, grows no further; it scrolls), the attach button, the size chip and Start (⌘↩). Attached files show as chips inside the box; a drop on the box attaches. Under the box: the reason for the guess, or three examples while it is empty.

### Board

Center: the plan (Plan, Flow for a spec with EXPERIENCE.md, Roadmap), or an open file. A New project's center is V3-0 / V3-1 instead (`ProjectBoard`): the project spec's files as cards, then FEATURES.md as a list in build order; Planned rows move up and down and are removed, Add feature lands above the first-version line, all in Swift once every file is written and answered. No Start Building or Send tasks: the Next card's Plan (⌘↩) opens the next Planned feature's own spec (V3-2), whose center shows, while its questions are asked, where it sits in the project, what Mel reads for it and its three files. Sidebar of a project with a project spec (V3-1): "Project spec" (opens its board) with its files, "Features · n of m done" from FEATURES.md (a row opens the feature's spec, or the list), then any other spec. Flow (V2-16): each flow of EXPERIENCE.md as 168 pt screen cards with their states (missing ones flagged) and criteria, branches below; a card opens EXPERIENCE.md. Roadmap (V2-15): TASKS.md's phases on grey cards, each task with its priority, the criteria it covers (text from REQUIREMENTS.md) and its check; Later stories without tasks in one line below. Right: "Mel needs you", 340 pt (drawn 300). While the agent runs, a working line sits above the center: what Mel is doing, the section a draft has reached, Watch and Stop. Under the center: Tell Mel with the result line or the unplaced offer above it. No window toolbar (the window's title bar is hidden): the center's header row (56 pt) has the spec's name and size chip, Idea › Plan › Build (Build goes there once the plan is ready, as Start Building), the status pill with "Write it now" while a file waits and the token total; the right column's header row has Files and Start Building. The right column is the window's inspector, full height. Banners above the center: stopped, and edited by hand.

### Build

V2-36 (Wave 11). Header row over the center (56 pt): the spec's name and size chip, Idea › Plan › Build (Plan reopens the board, V2-10), Tell Mel while Mel's column is closed, Send tasks, one primary button (Building… while a part runs, else Build the rest) and the info button: a popover with the branch, tokens building and in all, what Claude Code may do and Change in Settings. Center, up to 960 pt: "n of m things work" (the plan's criteria whose part is done, `Spec.criteria(of:)`; a plan without criteria counts parts) over one bar segment per criterion; then the steps as a timeline (26 pt nodes and a 2 pt rail). A done step is one line (its reports' first "works" sentence, else its parts); a locked step lists its parts; the open step is a grey tray of its parts. A part is a row (done with See report and Reopen; next with Build it; waiting with the reason) or, when it is the one that matters, a large card: building (the 4 steps from tool events, `BuildPhase`; the last step in plain words; Details; Stop; its criteria as checks, beside the card's main column from 540 pt, under it below), paused on a question or an Allow, stopped (Keep them / Undo them), a failed check (the output, Let Claude Code fix it), or ended without a commit. "You have changes Mel didn't make" sits above the progress. The part just done shows its report (V2-37) until the next part starts; See report opens any other: Works now as criteria cards (the run's sentence, the plan's rule and its id, Passed), Chosen for you as chips (the chosen one filled; another fills a card over Tell Mel, and Send changes the spec, then builds only that part again as a new commit, `SpecSession.rechoose`), Not yet, and the saved line with Reopen and Details. When every part is done the showcase (V2-38) takes the progress and the timeline's place: All n parts done, "Your first version is ready", the criteria grouped by the project spec's areas (`ProjectSpec.areas(of:other:)`, by each criterion's delta tag; untagged ones under More) with each run's sentence where a report has one, Chosen for you (three, then DECISIONS.md), See the parts (the timeline again), and one card: Put it into your app (Merge into main), the merge overlapping (V2-23), merged, or with a GitHub repo the pull request (checks running, ready, a failed check, merged; GH-4, GH-5). Mel's column: On GitHub, Before you merge (rules changed and added; Review the changes puts V2-34's card in the center) and Later (Plan them). A feature of a project spec (V3-3) has no Before you merge: once merged, its center is "<feature> is built" over one card, Update the project spec: How it works today (`specs/current/` rows by file), ARCHITECTURE.md (its patches as + and − lines), Decisions (all ticked; a ticked one moves to `specs/project/DECISIONS.md`), FEATURES.md (→ Done, and the next); Update and plan <next> (⌘↩, then V3-2), Update only, Not now. Swift does it, one commit on the base branch; then a line with what changed, Undo and Features above the showcase, or with Not now a line with Update the project spec. A patch that no longer places leaves ARCHITECTURE.md as it is and raises V2-7 on the project spec. The sidebar's row reads Built · update the project spec until then.

Mel's column (340 pt) slides in only when it holds something the center doesn't: a question or Allow card, Why Mel waits, a failed check or merge conflict, the pull request and merge, a report choice or Tell Mel's last change. Its title and a status line, then that card, Up next and How Mel builds; Tell Mel at its foot. While a part simply builds the column is closed, the center takes the width (960 pt at most) and Tell Mel is a header button (⌘K). After a run, Mel runs the task's `Verify` with `Check.run` (MelSystem): the user's login shell in the project folder, the last 20 lines kept. A task's state is `Spec.runs`; the last task done moves the spec to Done, Reopen moves it back to Building.

### Settings

A `TabView`: General (updates), Agents, Specs. Links that open Settings pick the tab first (`settingsTab`): the sidebar's agent line and Start's Change open Agents, Build's "Change in Settings" opens Specs.

### Sidebar

A 272 pt panel (drawn 244) inset 8 pt in the white window. A spec row's menu has Rename…, which changes the shown name only. The project button is a menu: the projects, "Locate …" for a missing one, Add Project…, Remove from the List, Move to Trash… (confirmed; the whole folder, code included, goes to the Trash; off while an agent runs). A gear at the end of the agent line opens Settings. The specs are one list with no group headers, Needs you first, then Building, then Done; "No specs yet" when there are none. View › Hide Sidebar (⌃⌘S). A spec row is 40 pt: dot, name, one line (`Spec.sidebarNote`). Dots: Needs you blue (#C93400 while stopped), Building blue ring, Done green. A row's menu moves a handed-off spec between Building and Done.

## What differs from the drawing

| Drawn | Built | Why |
|---|---|---|
| Codex chip, install row, "Use Codex instead", "Continue with the other agent", Default agent | hidden | OQ #7, #28 |
| "Ask me before an agent changes the plan" | hidden | OQ #28 |
| V2-11 to V2-14 Tell Mel pinned under the steps | the right panel, in place of How building works | OQ #38: the box at the bottom was far from the card and looked like nothing happened |
| V2-11 "Check output" chip from a failed card | not sent | OQ #37: the output is for fixing code (Let Claude Code fix it), not for changing the plan |
| V2-12 working line names TASKS.md and the tasks | "Changing the passages your request touches" | OQ #37: which tasks change is known only when the reply arrives |
| V2-3 "2 of 7 tests failed", "· 9 tests" | "The check failed", "Check passed at 14:02" | Mel runs any project's command and can't count its tests |
| V2-36 Mel's column 300 pt, sidebar 244 pt | 340 pt and the app's 272 pt sidebar; the running card's checks wrap under its main column below 540 pt | As on the board; the center is narrower than drawn |
| V2-36 the running card's plain sentence (Checking the booking…) | Claude Code's last `Status:` line; before the first, the last tool step in plain words and a fixed line per step | The status line costs about 20 tokens a step |
| V2-37 an icon per criterion (calendar, offline, tap); "3 checks passed"; Details with the commit, the files changed and the time taken | one check mark; "its check passed"; Details with the check, the branch, tokens and what wasn't allowed | Mel runs one `Verify` per part and keeps no commit or file list after a run |
| V2-36 "You can leave. Mel lets you know when this part is ready." | "You can leave this screen. Mel lets you know if it needs you." | Mel notifies only for a question or an Allow; the ready notification is later (OQ #52) |
| V2-38 Open a pull request next to Merge into main | not shown | With a GitHub repo Mel opens the pull request itself (GH-4); without one there is nowhere to open it |
| V2-38 Review the changes opens V2-34 as its own screen | V2-34's card in the center, Not now goes back | One screen less; the card was already built |
| V2-40 Undo them on a failed check | not shown | The run committed before Mel's check; Let Claude Code fix it goes on in the same run |
| V2-36 checks ticking one by one | a part's criteria turn together when its `Verify` runs | OQ #52 |
| V2-3 for a Quick fix | one task, "the fix SPEC.md describes", no check command: done once its commit is there | SPEC.md has no TASKS.md |
| "Task 3 of 7", "Merged yesterday" in the sidebar | "Building with Claude Code", "Built"; the user moves a spec to Done | OQ #34: Mel doesn't watch the coding agent |
| "Save specs to", Settings › Advanced | hidden | Not configurable; nothing to hold |
| "Read 2 days ago" in Settings › Specs | left out | No date kept |
| Quick fix chip "1 question, 1 file" | "1 file" | The intake may ask two |
| Time estimates | hidden | OQ #17 |
| sidebar 244, inbox 300, answer pills, Stop in the toolbar | sidebar 272, inbox 340, one answer per row with wrapping text, Stop in the working line | The user's feedback on 0.5: too narrow, answers ran out of the column, writing wasn't visible |
| a window toolbar over the three columns, the sidebar a panel drawn inset | no toolbar: each column has its own header row; the system sidebar and the inspector, each full height | The user's feedback on 0.9: in full screen macOS drew the toolbar as a band of its own (a line over the sidebar, white over the grey right column), and content scrolled under the toolbar |
| full screen: the header rows 28 pt below the screen's top | no inset | The user, 2026-11-30: the inset showed as an empty band under the menu bar. The title bar that slides down on hover covers the header for that moment, as in Safari |
| the header's name, size chip and status pill always shown beside Idea › Plan › Build | in a narrow center the size chip goes first, then the status pill's words (the dot stays, the words in its tooltip), then the steps' words, then the steps | Mel's column is 340 pt and the sidebar 272 (drawn 300 and 244); nothing may raise the window's minimum width |
| not drawn | a sheet asking a New project's name after Start | The user's request: its folder takes the name |
| not drawn | Spec language row in Settings › Specs | Added in 0.4 (OQ #5) |
| not drawn | Settings › General with the update controls | Sparkle, since 0.2 |
| not drawn | Settings › General › Appearance (Same as the Mac / Light / Dark) | User feedback 2026-11-27; applied to every window through `NSApp.appearance` |
| not drawn | Settings › Agents › Models: Writing and changes (Opus 5.5), Questions and checks (Sonnet 5.5), Building (Sonnet 5.5) | OQ #12, #30 |
| V2-6 Settings › Specs › Project group | PROJECT Settings… on the sidebar's project menu, a sheet (`ProjectSettingsSheet`): What Mel knows, While building, Rules | The user, 2026-11-28: project settings apart from the app's |
| Settings panes 640 / 680 wide | every pane 680 | Switching panes changed the width from the right; now only the height changes |
| Tell Mel: ⌘Return sends | Return sends, ⌥Return adds a line; the expand button opens a 640 × 440 editor where ⌘Return sends | User feedback 2026-11-27: long requests pushed the panel and Enter didn't send |
| not drawn | not signed in / not working on Start's agent line; attached file chips on New | States the drawing doesn't cover, in the drawn components' look |

## Motion

One curve for the board, the sidebar and screen changes (`Animation.board`, a 0.28 s smooth spring) and one entrance for banners and cards (`AnyTransition.drop`: fade in from 6 pt above). Animations are tied to the value that changed (`.animation(_:value:)`), never to a whole view, so streaming text doesn't animate. The only repeating animations are the system spinner and the writing file's dot; both stop with Reduce Motion or when the run ends.

## Copy and tone

Short, plain sentences, no jargon, no exclamation marks. Title Case for buttons and menu items ("Start Building", "Check Again"), sentence case for links and quiet actions ("Write it now", "Something else…"). Ellipsis on buttons that open more UI. The words Mel uses for itself: "Mel" does things, "Claude Code" writes and builds. No time estimates.
