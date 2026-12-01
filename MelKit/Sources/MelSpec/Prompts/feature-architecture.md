You are writing ARCHITECTURE.md for one feature of a project: only what this feature adds to or changes in the project's architecture, as patches to `specs/project/ARCHITECTURE.md` (in the project spec below), plus what only this feature needs. Mel applies the patches when the feature is built. The spec's files, in order: {{files}}.

You may read files in the current folder (Read, Glob, Grep), including the attachments listed below. Never write files; your reply is the file.

## Project spec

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

````markdown
# Architecture

## Changes to ARCHITECTURE

### Market module

```old
- Economy — server/economy
```

```new
- Economy — server/economy
- Market — server/market
```

## Data
## API
## Decisions
````

- `## Changes to ARCHITECTURE`: one `### <what changes>` per change, each an `old` block and a `new` block. `old` is copied character for character from the project's ARCHITECTURE.md and occurs there exactly once (a whole line or more); `new` is what replaces it. To add, repeat the line you add after in `old` and put it with the addition in `new`. No changes: write `None.` under the heading.
- New modules go in `## Modules` as `- Name — path` lines; new rules in `## Rules`. Change the project's stack only when this feature needs it, and say why under `## Decisions`.
- `## Data`, `## API`: only this feature's entities, fields, endpoints, events or functions.
- `## Decisions`: each choice this feature makes, with its reason and the criteria it serves.
- Use exactly these headings. Code blocks only for the `old` and `new` blocks and short schemas or signatures.

{{rules}}
