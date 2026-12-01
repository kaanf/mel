# Changelog

All notable changes to Mel. Versions follow [Semantic Versioning](https://semver.org); this file follows [Keep a Changelog](https://keepachangelog.com).

Downloads: [GitHub Releases](https://github.com/kaanf/mel/releases). From v0.2 on, Mel updates itself (**Mel › Check for Updates…**).

## [Unreleased]

## [0.23] · 2026-12-01

### Changed
- **New product is now New project.** Mel writes the project spec first: what the product is, how it is built, how it looks, and its features in build order. You can reorder, remove and add features on the board without an agent run.
- **One feature at a time.** Plan the next feature and it gets a small spec of its own, with a few questions about what's new. Mel shows what it reads for it, and its architecture lists only what the feature changes. The sidebar shows the project spec and the features with their state.
- **A built feature updates the project spec.** Once a feature is merged, one card shows what changes: how the app works today, the architecture changes, the decisions to keep for the whole project (untick the ones that were only for this feature) and the feature marked Done. Mel does it without an agent run, in one commit, with Undo, and can plan the next feature right after.
- **What Mel knows about a project is in `specs/project/`.** It used to be four files in the hidden `.mel/project/`; now it is PRODUCT.md and ARCHITECTURE.md next to your specs, with the rules every agent follows under ARCHITECTURE.md › Rules. A project Mel read before shows as not read yet: Read Again in its settings reads it into the new place.

### Fixed
- **A later task can add tests to a test file an earlier task wrote.** When every task's tests share one file, the second task's tests run used to stop with "wrote no test files". It may now add cases to that file; Mel still fails it if it changes or removes one of the earlier tests.
- **A pull request with a failed GitHub check can be merged.** When a check failed in one run but passed in another, or a review bot reported a failure, the build had no Merge button. Now it has Merge anyway.
- **A merge GitHub refuses says why.** The error used to be lost, so Merge seemed to do nothing. For example, Merge when checks pass needs auto-merge turned on for the repo.

## [0.22] · 2026-11-30

### Changed
- **A calmer layout.** The sidebar lists your specs in one list, the ones waiting for you first, without empty group headings. View › Hide Sidebar (⌃⌘S) hides it.
- **The build gets the whole window.** While a part builds, Mel's column stays closed and Tell Mel sits in the header (⌘K). The column slides in when Mel needs you (a question, an Allow, a failed check) or when the build is ready to merge.
- **You always see where a spec is.** New, the plan and the build show Idea › Plan › Build at the top. Plan takes you from the build back to the plan, Build takes you from a ready plan to building.

### Fixed
- **No empty band in full screen.** The strip under the menu bar is gone; the header starts at the top of the screen.

## [0.21] · 2026-11-30

### Fixed
- **The window fits the screen again, and full screen works.** While a part was building, the window could no longer get narrower than it was, so it grew past the edge of the screen and full screen failed with an error. It now shrinks as you'd expect and goes full screen again.
- **The sidebar is back to its full width.** It had come up narrow, cutting project and spec names short.

## [0.20] · 2026-11-29

### Fixed
- **Tell Mel can change a part's tests.** When you tell Mel to change what a part must do before it's done, its tests are written again from the new wording on the next run. Before, the old tests stayed locked and the part kept failing on a rule you had already changed.

## [0.19] · 2026-11-29

### Fixed
- **Tests that work from the start.** The agent that writes a part's tests now runs them once before Mel locks them, so a test that can't even load or compile is fixed right away instead of stopping the build later.

## [0.18] · 2026-11-29

### Fixed
- **A missing tool stops Run before it starts.** If a task's check needs a program that isn't installed on your Mac (for example Godot), Mel says so on the task's card instead of running Claude Code for nothing. Install it and press Run again.

## [0.17] · 2026-11-29

### Added
- **Ask Mel about a question.** Not sure how to answer? Press **Ask Mel about this** on the question card and talk it through, for example "How would Kotlin and Spring Boot be?". Mel answers from your idea and your answers so far, and offers the options that fit as buttons. The talk never goes into your spec; only the answer you pick does.
- **Tests before each part.** Each task in the plan says what must hold for it to be done. Before Mel builds a part, another agent writes a test for each of those items, and the part can't change them to pass. Choose who writes them, Claude Code or Codex, and the model, in **Settings › Building**. The build card shows the tests step and which tests are locked. When a part is done, anything a test can't judge waits for you under **Your turn**: press **Looks right**, or **Not right…** to tell Mel what to fix.

### Changed
- **Full screen works.** The title bar that slides down in full screen no longer covers the buttons at the top of the window, so you can reach the window buttons and leave full screen (or press ⌃⌘F).
- **Shorter Settings.** Settings has five tabs now: General, Agents, Models, Specs and Building. Building holds what happens when you start building and who writes the tests, so no tab runs off the screen.
- **Fewer tokens after your own edits.** Moving a story to Later, Remove and Undo no longer send the whole file to Claude Code again on the next run; Mel tells it just what changed.
- **Clearer token rows.** The tokens Claude Code spends reading a file back after writing it now show on that file's row, not under Changes.

## [0.16] · 2026-11-29

### Changed
- **Mel asks more, and deeper.** A new product gets about 10 opening questions (a feature about 5), and each file can ask up to 6 more. Mel asks which technology to use, and adds the topics your kind of product needs, such as art style, camera and engine for a game. What your idea states outright, like "2D pixel art", is kept: a quick first version cuts features, never what the product is. ARCHITECTURE.md now opens with the stack.

## [0.15] · 2026-11-29

### Changed
- **A calmer Build.** Progress counts what your app can do, not tasks. The steps are a timeline; only the part being built, paused, stopped or failed is large, with its four steps (read the plan, write, check, save) and its checks. Mel's column says what's next and asks only when it needs you. Branch and tokens moved under the info button.
- **See what each part made work.** While a part builds, Mel shows what it is doing in one plain sentence. When it's done, its report lists what works now with the plan's rule for each, and the choices Mel made as chips: pick another and Mel changes the spec and builds only that part again.
- **Your first version, shown.** When every part is done, Build shows what the app can now do, grouped by area, the choices Mel made, and one card to merge it (or the pull request, with GitHub). Before you merge, Mel offers to write down how the app works now.
- **Errors show where they happened.** A task's error appears on that task's card, a Tell Mel error in the Tell Mel panel, a merge error on the merge card and a project spec error on its card, instead of at the bottom of Build. One error no longer replaces another.

### Removed
- **Copy prompt on Build.** Mel always builds each task itself with your Claude Code. Copy prompt, Check it, Mark done without the check, Copy fix prompt, Show prompt and Open Terminal here are gone; a failed check offers Let Claude Code fix it.

## [0.14] · 2026-11-28

### Added
- **Project settings.** A project's own settings left the app's Settings window: open them from the project menu at the top of the sidebar (PROJECT Settings…). They hold what Mel knows about the project, how the app works today, what tasks may do while building and the rules every agent follows.
- **Let a project's tasks run anything.** In a project's settings, Tasks may run anything without asking: a task in that project runs any command and changes any file without a question. Spec files (`specs/` and `.mel/`) stay closed. Off by default, since a task can then also push, delete or install.

### Fixed
- **A task asks instead of giving up.** When a task needed a file outside its own folders, it stopped with "The run ended without a commit" and never asked. It now makes the change and Mel asks you to allow it, like it does for commands.

## [0.13.1] · 2026-11-28

### Fixed
- **Always allow in this project now sticks.** It used to save the exact command, so the next slightly different one (`pnpm test --watch`, another `cat`) asked again, and long multi-line commands could not be read back at all. It now allows the command's start, like `pnpm test` or `mkdir`, for each part of a chained command.
- **Tasks stop asking to read files.** Claude Code often reads with `cat`, `grep`, `sed -n` or `git status`; each of these asked for permission. Commands that only read now run without asking, and anything that writes (`>`, `sed -i`) still asks.
- **A task can commit again.** A commit written as `git -C <folder> commit` didn't match Mel's rule, so the task ended without a commit. It goes through now, and Always allow on such a command keeps `git commit`, not every git command.

## [0.13] · 2026-11-28

### Added
- **Tasks ask before running something new.** When a task wants a command its rules don't cover, like `pnpm install`, Claude Code now waits instead of being refused. Mel shows the command on Build and in a notification: Allow Once or Deny, or allow it for the rest of the task or always in this project. Always-allowed commands are listed in Settings › Specs, where you can take them back. Spec files are never opened up.
- **A sound of Mel's own** for its notifications.

## [0.12.2] · 2026-11-28

### Added
- **Sent issues close themselves.** The pull request Mel opens after the last task says `Closes #12` for each task you sent to GitHub Issues (or `Closes YOG-102` for Linear, with its GitHub integration), so they close when it is merged.

### Fixed
- **Send tasks to GitHub Issues works after a restart.** When Mel opened straight into a project, it didn't look for the gh command, so Create issues stayed disabled and building skipped pushing to GitHub and opening the pull request.

## [0.12.1] · 2026-11-28

### Fixed
- **The window no longer grows past the screen.** After a long change summary under Tell Mel, the window could become taller than the screen, stop scrolling and refuse full screen.

## [0.12] · 2026-11-28

### Added
- **Tell Mel panel.** Mel's column has a Tell Mel bar (⌘K) that opens a large panel: choose where the change goes (Let Mel decide or one file), attach files, dictate, and send. While Mel works you see its steps; afterwards every change is listed by file with before and after, and you can undo any single change or all of them.
- **How the app works today.** Mel keeps a project spec in `specs/current/`: one file per area of your app, each rule with an id like B-2.1. It is written the first time Mel reads a project, every new spec is checked against it, and a requirement that changes how the app works today asks you which rule should hold. When every task is built, Update the project spec merges the changes by id, with no agent run.
- **Technical change.** A fourth size for refactors, migrations, upgrades and performance work: Mel designs the change first (ARCHITECTURE.md), then what must keep working.
- **Send tasks.** Send the plan's tasks to GitHub Issues (through gh) or Linear, one issue per task with its criteria as a checklist. Tasks already sent are skipped.
- **Diagrams.** A mermaid flowchart in a spec file is drawn in the Formatted view, with what the spec changes in blue and what it adds in green.
- **Split suggestion.** An idea that describes two separate features is offered as two specs on New.
- **A model for each step.** Settings › Agents lets you pick the model for questions, the product files, ARCHITECTURE.md, TASKS.md, checks, Tell Mel changes and building.
- **Two new switches in Settings › Specs.** Write criteria as When / Then (turn it off for classic EARS, WHEN … THE APP SHALL …) and Suggest splitting big requests.

### Changed
- **Criteria read WHEN … THEN ….** New specs write every acceptance criterion as one WHEN … THEN … sentence, shown with small WHEN / THEN labels.
- **Bug fixes have a clear shape.** A Quick fix's SPEC.md says what happens now, what should happen, what must not change and the one check that proves the fix.
- **Questions are easier to answer.** The first questions show your answers so far, number keys and the likely answer; decision cards are grouped by file with one open at a time.

## [0.11] · 2026-11-28

### Added
- **Run the rest.** On Build, Run the rest runs the open tasks one after another with your Claude Code and stops when Mel needs you: a question, a failed check, changes to commit first, or Stop.
- **Merge into main without GitHub.** When every task ran in Mel, Merge into main brings the spec's branch into the branch you started from and deletes it. If main changed meanwhile and files conflict, nothing is merged: Claude Code can resolve it in one more run (with its cost shown and a report afterwards), or you resolve it in Terminal.
- **Refresh the GitHub repo list** on Start and in the repo choice.
- **Let Claude Code fix it.** When a task run in Mel fails its check, Claude Code goes on in the same session with the check's output, so the fix costs little.

### Fixed
- **Task runs can make their scripts runnable and run the check.** A plan that names files (like `bin/tip.sh`) instead of folders left Claude Code unable to `chmod +x` them, so the check never ran and nothing was committed.

## [0.10.1] · 2026-11-28

### Fixed
- **A task run in Mel can commit when its check installs packages.** A check like `pnpm test` fills `node_modules`; with no `.gitignore` the run couldn't leave it out and stopped before committing. A run may now write `.gitignore` and unstage files, and keeps what tools make out of git.
- **A run that ends without a commit says why.** Instead of "No commit for task N yet", the card shows what the run couldn't do (for example, a file it needed outside the task's folders), with Run again, Check it and Tell Mel about this.
- **Plans give each task the files it needs.** A task that creates a package now changes its whole folder, and a task that adds a dependency may change the manifest and lockfile. This applies to plans written from now on; for an existing plan, tell Mel which files a task needs.

## [0.10] · 2026-11-28

### Added
- **GitHub.** Mel connects to GitHub through your GitHub CLI (`gh`); it keeps no token of its own. Start shows your account and your repos on an On GitHub tab, and clones one that isn't on your Mac. A new product can get a new GitHub repo (private or public) or use one you already made. A project that's only on your Mac connects from the project menu.
- **Push and pull request.** With a GitHub repo, each task is pushed to the spec's branch once its check passes. When the last task is done, Mel opens one pull request with what works now and what was decided, shows GitHub's checks, and merges it from Build (squashed, the branch deleted, your Mac back on an up-to-date main). Merge when checks pass waits for GitHub's checks.

### Fixed
- **Start Building says why it didn't start.** If committing the spec failed, the button did nothing; the reason now shows in the right column.
- **The sidebar sits right under the window's buttons.** The gap above the project at the top of the sidebar is gone.

## [0.9.1] · 2026-11-27

### Changed
- **Three clean columns.** The sidebar, the plan and Mel's column on the right each run the full height of the window with their own header; the title, status and tokens sit over the plan, Files and Start Building (or Open Terminal here) over the right column. Full screen no longer shows a separate band with a line over the sidebar, and the plan no longer scrolls under the title.

### Fixed
- **The window fits the screen again.** With a spec's board open, the window could grow past the bottom of the screen and refuse to shrink, and full screen cut off the top and bottom. It now resizes freely and full screen shows everything.

## [0.9] · 2026-11-27

### Added
- **Run a task in Mel.** On Build, Run starts a task with your own Claude Code, on the spec's own branch. You see what it does as it goes, in plain words, and can stop it. It may change only the task's folders, run its check and commit; anything else is refused and listed. When it's done, Mel runs the check, and the task's report says what works now, what was decided while building (also in DECISIONS.md, each with Change…) and what's left. Copy prompt is still there.
- **A task asks when it matters.** Claude Code stops only for something users would see or that is hard to undo. The question shows in Mel's column with what each answer means; your answer goes into DECISIONS.md and the task goes on where it stopped.
- **Fewer, fuller tasks.** A task now builds a piece together with its tests, and Claude Code runs only the task's check instead of its own extra tries, so a plan has fewer runs and uses fewer tokens. What it wasn't allowed to do is folded away in the report.
- **Uncommitted changes are safe.** Run won't start over your own uncommitted work: commit it or put it aside first. A stopped task keeps its changes for Run again, or Undo puts them in a git stash.

### Changed
- **Roadmap instead of Build order.** The board's Roadmap shows the whole plan: phases, each phase's tasks, and under each task what it delivers, one criterion per line. New specs group their tasks into named phases; older ones are grouped by priority.
- **Tell Mel sends on Return.** ⌥Return adds a line. For a long request, the expand button opens a larger box. On Build, the panel is wider and what you sent scrolls instead of pushing the box off the bottom.
- **Choose the models and the theme.** Settings › Agents › Models sets the model for writing and changes, the one for questions and checks, and the one that builds tasks (Sonnet by default, close to Opus on a clear task at half the price). Each kind of run also gets its own effort, and reading your project uses Haiku. Settings › General › Appearance picks Light, Dark or the Mac's setting. Every Settings pane is now the same width.
- **Flow instead of Screens.** For a new product, Flow shows every flow as screen cards with their states, and the branches under them. A state the spec doesn't describe yet is flagged, so you see the gap before building. A card opens EXPERIENCE.md.

### Fixed
- **Full screen.** The toolbar no longer draws its own band with a line over the sidebar and Mel's column.

## [0.8.1] · 2026-11-27

### Fixed
- **Tell Mel on Build changed nothing.** When Claude Code added questions after its changes, Mel couldn't read the reply and dropped it without saying so. Mel now reads the changes and ignores what follows, and Claude Code is told not to add questions there.

### Changed
- **Tell Mel works like a chat.** What you send moves up out of the box at once, with the result under it. If something goes wrong, the panel says so and your text comes back into the box.

## [0.8] · 2026-11-27

### Changed
- **Tell Mel opens next to the tasks.** "Tell Mel about this" now turns the right panel into Tell Mel, with the task already filled in and the text box at the bottom, like a chat. "Tell Mel something the plan missed" at the bottom of the panel opens it for anything else.
- **A task is done when it's committed.** Each task's prompt asks Claude Code to commit with a Conventional Commits message ending in `Mel-Task: spec/3`. Check it and Mark done wait until git has that commit, so a task can't be marked done before the work is in.
- **Wide windows and full screen** show the tasks of an "at the same time" step side by side, sharing the width.

## [0.7] · 2026-11-27

### Added
- **Tell Mel while you build.** The Build screen has a Tell Mel box under the steps for what a task turned up: a missing state, a task that should be split, a wrong assumption. "Tell Mel about this" on a running or failed task says which task it came from. Mel patches the spec; a task whose prompt changed after you copied it says **Prompt changed · Copy again**, a finished task whose text changed says **Changed after done** and stays done until you reopen it, and new tasks show up in their step.

## [0.6] · 2026-11-27

### Changed
- **A new Build screen.** After the plan, Mel shows the tasks in steps: what runs alone, what can run at the same time in separate terminals, and what must wait. Copy a task's prompt into Claude Code; when it's finished, press **Check it** and Mel runs the task's check on your Mac, with no tokens. A failed check shows the error and a fix prompt. When every task is done, the spec moves to Done. **‹ Plan** takes you back to the plan.
- **Large specs scroll smoothly.** The board and the Build screen no longer re-read the files while you scroll.
- **Specs use far fewer tokens.** Mel now writes a spec in one ongoing Claude Code conversation, the way you would in Terminal, instead of sending every file again with each answer or change. What Claude has already seen comes from Claude's cache.

## [0.5.2] · 2026-11-27

### Added
- **Move a project to the Trash.** The project menu has Move to Trash…: after you confirm, the whole folder, code included, goes to the Trash, where you can get it back.
- **A Settings button** at the bottom of the sidebar, next to the Claude Code line.

### Changed
- **Mel picks the model.** Files and changes are written with Claude Opus 5.5; the first questions, the check and reading your project use the faster Claude Sonnet 5.5. Your Claude Code default model no longer matters.

## [0.5.1] · 2026-11-27

### Added
- **Dark mode.** Mel follows your Mac's appearance.
- **Name a new product.** Start asks what it is called; its folder takes the name. "Let Mel name it" keeps the old behavior.
- **Rename a spec.** Right-click it in the sidebar and choose Rename…. Mel still names a feature or a fix from your idea.
- **You can see Mel working.** While a file is written, a line under the toolbar says which file and which section it has reached, with Watch to read along and Stop. The file's dot pulses.

### Changed
- **Wider sidebar and question column**, so names and answers fit.
- **Answers on a card are one per row** and wrap, instead of pills that ran out of the column. Long "It must also" items wrap too instead of running under the question column.
- **Smoother.** Cards, banners, stories and screens now fade and slide into place instead of jumping.

## [0.5] · 2026-11-27

### Added
- **One board instead of thirteen screens.** Write what you want in one box and press Start. Mel asks up to three questions, then writes the files one at a time. You answer its questions in one place, "Mel needs you", and read a plan instead of approving files. The Markdown files are still there, one click away under Files.
- **Tell Mel.** One field under the plan: say what to change, add or remove in your own words. Mel changes only the passages it touches, logs why in DECISIONS.md, and you can undo it.
- **Remove and move stories.** Remove a story with everything built on it, or move it between First version and Later at once, with no agent run.
- **Ready.** One button, Build with Claude Code, opens Terminal with task 1. Task prompts and the files are below it.
- **Settings › Specs.** The defaults Mel no longer asks about: guessing small details, token use, the editor for Open in Editor, AGENTS.md, the Git commit, spec files in the sidebar, and the rules every agent follows.
- **Token use.** The board shows how many tokens a spec has used so far. Click it to see the split: questions, each file, checks and changes.

### Changed
- **Start in one screen.** Pick a repo, drop a folder or start from an idea. Mel reads the project in the background while you write.
- **Sidebar.** Specs of the current project in three groups: Needs you, Building and Done. Switch projects from the menu at the top.
- **No approval step.** Specs from 0.4 that were in review or in Analyze open on the board with their files and open questions.
- **Changes are patches.** When you answer a question or ask for a change, Claude Code sends only the passages that change and Mel puts them in place. The rest of the file stays word for word, and the run is shorter and uses fewer tokens. If Mel can't find where a change goes, nothing is changed and you can choose to rewrite that file.
- **Cheaper checks.** Mel checks by itself that every first-version criterion and quality requirement has a task. Claude Code only looks for contradictions between files, once, after the last file.
- **Settings has tabs:** General (updates), Agents and Specs.

### Removed
- The separate Discovery, Drafting, Review, Analyze and Refine screens, "Builds on" and the size picker on New Spec: the board and the size guess replace them.

## [0.4] · 2026-11-26

### Added
- **Spec language.** Welcome asks whether Claude Code should write your specs in English or Turkish; change it any time in Settings. Each spec keeps the language it was started in.

### Fixed
- Confirming an assumption no longer makes the assumptions below it show the confirmed text.

## [0.3] · 2026-11-24

Mel v2: a new design for the whole app.

### Added
- **Projects.** Pick a repo once; Mel reads it and writes short project context files that every spec and agent reads first, so new work extends your code instead of rebuilding it.
- **Three sizes.** Quick fix (one SPEC.md), Feature (Requirements, Architecture, Tasks) or Product (adds Product and Experience).
- **Analyze.** Before handoff, Mel checks the files against each other: contradictions, requirements with no task, uncovered quality needs, scope creep. Fix an issue with one click; a recheck keeps open issues and only adds real new ones.
- **Refine.** Edit an approved file, even in another app, and Mel marks what is now out of date, records why in DECISIONS.md, and updates only the affected parts.
- **Handoff.** A ready-to-paste prompt per task, with what it builds and how to verify it, plus an optional AGENTS.md written when you finish.
- Mel names the spec from your idea if you leave the name empty.

### Changed
- Discovery is replaced by a short intake: a few questions up front, then a short second round for gaps found in the draft.
- DESIGN.md is split into EXPERIENCE.md (Product) and ARCHITECTURE.md.
- Specs started from an idea without a repo go to ~/Developer.
- New look, light mode.

## [0.2.1] · 2026-11-23

The first version that arrives as an in-app update.

### Changed
- New honeycomb app icon.
- In narrow windows the toolbar keeps a short "Needs you" status instead of cutting it off.

### Fixed
- Pressing ↑ on PRODUCT.md in the sidebar now moves to Discovery.

## [0.2] · 2026-11-23

### Added
- **In-app updates.** Check for Updates… in the Mel menu and in Settings. This is the last version you install by hand.
- **Phased Discovery.** Questions come in file order (Product → Requirements → Design → Tasks), and each phase opens with a question you answer in your own words.
- The inspector groups coverage by phase.

### Changed
- DESIGN.md now starts with a User experience section.

### Fixed
- Toolbar status text no longer touches the edges of the toolbar.

## [0.1] · 2026-11-23

The first build: turn an idea into a four-file Markdown spec (PRODUCT, REQUIREMENTS, DESIGN, TASKS) with the Claude Code already on your Mac.

### Added
- Finds Claude Code on your Mac, even when Mel is opened from the Dock, and helps you sign in.
- Discovery: multiple-choice questions (keys 1–4), "You decide", Draft Now, and a coverage list.
- Drafting with a live preview and activity log. Stop and Resume continue where the agent left off.
- Review with assumptions to confirm or change, then Approve to unlock the next file.
- Mel is the only writer of your spec files; your own edits are never overwritten.
- Recovery when Claude Code stops (usage limit, signed out, crash), with a notification when you can continue.
- Spec ready: start command for Terminal, Show in Finder, optional Git commit of the spec.
- Library of specs in the sidebar; missing folders can be located again.
- Signed with Developer ID and notarized by Apple.

[Unreleased]: https://github.com/kaanf/mel/compare/v0.23...HEAD
[0.23]: https://github.com/kaanf/mel/compare/v0.22...v0.23
[0.22]: https://github.com/kaanf/mel/compare/v0.21...v0.22
[0.21]: https://github.com/kaanf/mel/compare/v0.20...v0.21
[0.20]: https://github.com/kaanf/mel/compare/v0.19...v0.20
[0.19]: https://github.com/kaanf/mel/compare/v0.18...v0.19
[0.18]: https://github.com/kaanf/mel/compare/v0.17...v0.18
[0.17]: https://github.com/kaanf/mel/compare/v0.16...v0.17
[0.16]: https://github.com/kaanf/mel/compare/v0.15...v0.16
[0.15]: https://github.com/kaanf/mel/compare/v0.14...v0.15
[0.14]: https://github.com/kaanf/mel/compare/v0.13.1...v0.14
[0.13.1]: https://github.com/kaanf/mel/compare/v0.13...v0.13.1
[0.13]: https://github.com/kaanf/mel/compare/v0.12.2...v0.13
[0.12.2]: https://github.com/kaanf/mel/compare/v0.12.1...v0.12.2
[0.12.1]: https://github.com/kaanf/mel/compare/v0.12...v0.12.1
[0.12]: https://github.com/kaanf/mel/compare/v0.11...v0.12
[0.11]: https://github.com/kaanf/mel/compare/v0.10.1...v0.11
[0.10.1]: https://github.com/kaanf/mel/compare/v0.10...v0.10.1
[0.10]: https://github.com/kaanf/mel/compare/v0.9.1...v0.10
[0.9.1]: https://github.com/kaanf/mel/compare/v0.9...v0.9.1
[0.9]: https://github.com/kaanf/mel/compare/v0.8.1...v0.9
[0.8.1]: https://github.com/kaanf/mel/compare/v0.8...v0.8.1
[0.8]: https://github.com/kaanf/mel/compare/v0.7...v0.8
[0.7]: https://github.com/kaanf/mel/compare/v0.6...v0.7
[0.6]: https://github.com/kaanf/mel/compare/v0.5.2...v0.6
[0.5.2]: https://github.com/kaanf/mel/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/kaanf/mel/compare/v0.5...v0.5.1
[0.5]: https://github.com/kaanf/mel/compare/v0.4...v0.5
[0.4]: https://github.com/kaanf/mel/compare/v0.3...v0.4
[0.3]: https://github.com/kaanf/mel/releases/tag/v0.3
[0.2.1]: https://github.com/kaanf/mel/releases/tag/v0.2.1
[0.2]: https://github.com/kaanf/mel/releases/tag/v0.2
[0.1]: https://github.com/kaanf/mel/releases/tag/v0.1
