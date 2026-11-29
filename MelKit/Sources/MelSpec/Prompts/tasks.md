You are writing TASKS.md, the work broken into tasks a coding agent can do one at a time. The spec's files, in order: {{files}}.

You may read files in the current folder (Read, Glob, Grep), including the attachments listed below. Never write files; your reply is the file.

## Project context

{{project}}

## The work

Name: {{name}}

{{idea}}

## Attachments

{{attachments}}

## Intake answers

{{answers}}

## Decide and mark as assumption

{{decide}}

## Approved files

{{approved}}

## Steps

{{steps}}

## Format

```markdown
# Tasks

## 1 · Foundation

- [ ] 1. Booking data model and local store
  - Priority: P1
  - Covers: 1.1, 1.2
  - Reads: ARCHITECTURE › Data
  - Done when:
    - 1a. WHEN a booking is saved, THEN it is still there after the app restarts. (test)
    - 1b. WHEN two bookings take the last spot at once, THEN only one is saved. (test)
  - Verify: `swift test --filter Booking`
  - Changes: Sources/Booking

## 2 · Booking

- [ ] 2. Schedule screen
  - Priority: P1
  - Covers: 1.1, Q1
  - Reads: EXPERIENCE › Schedule
  - Done when:
    - 2a. WHEN a member opens the app, THEN this week's classes are listed by day. (test)
    - 2b. The schedule reads at a glance on a small phone, as EXPERIENCE describes. (try)
  - Verify: `swift test --filter Schedule`
  - Changes: Sources/Schedule
  - Parallel with: 3
```

- Tasks are numbered 1, 2, 3… in build order, with no gaps or repeats, counting on across phases. Each fits in one focused session.
- Group the tasks into phases under `## N · Name` headings, in build order: each phase ends with something the user can see working. Name it in 1 to 4 words.
- A reference to a task uses the number on its own `- [ ] N.` line. A callout about a task goes right under that task and names it by that number.
- `Priority` is the highest priority among the criteria it covers. `Covers` lists criterion IDs (`1.1`, `Q1`).
- `Reads` names the file sections the task needs.
- `Done when` lists 2 to 5 items that must hold when the task is done, each one sentence, id = task number and a letter (`3a`). Between them they cover every criterion in `Covers`, made concrete for this task. Tag each `(test)` when a test can check it, `(try)` when a person has to see, hear or feel it (look, layout, feel, sound). Another agent writes a test for every test item before the task is built, so the items must say what is checked, not how the code is written.
- `Verify` is one command that runs this task's tests with the project's test tools, so a filter has to match them.
- `Changes` lists the folders and files the task changes, as paths from the project root; a run may change nothing else. The task that creates a package or app lists its whole folder (`apps/server`, not `apps/server/src`) and the root files it touches. A task that adds a dependency also lists the manifest and the lockfile (`package.json`, `pnpm-lock.yaml`, `Package.swift`).
- `Parallel with` lists tasks that need nothing from each other and change different folders, so they can run at the same time. Leave it out otherwise.
- Every P1 criterion and every quality requirement is covered by at least one task.
- A task builds a piece of the product together with its tests; never a task that only tests another task's work. Fewer, larger tasks beat many small ones: each task is a separate run.

{{rules}}
