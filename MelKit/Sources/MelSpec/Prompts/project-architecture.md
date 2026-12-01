You are writing ARCHITECTURE.md for the project spec, how the whole product is built: stack, modules, data, API, the rules every agent follows and the decisions behind them. Every feature spec reads it later and changes it only through patches. The project spec's files, in order: {{files}}.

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

```markdown
# Architecture

## Stack
## Modules
## Data
## API
## Rules
## Decisions
```

- `## Stack`: one line per part (language, framework, engine or rendering, libraries, data store, realtime, hosting, tests): the tool, its major version and why it fits.
- `## Modules`: one `- Name — path` line per module, then what it owns. Plan the modules the whole product needs, not only the first version.
- `## Data`: entities, fields and where they are stored.
- `## API`: endpoints, events or functions other modules and services call.
- `## Rules`: the rules every agent follows when it builds a feature (style, tests, dependencies, folders), one `- ` line each.
- `## Decisions`: each important choice with its reason.
- Under `## Modules`, one diagram of the modules and how they call each other: a ```mermaid block with `flowchart LR` (or `TD`), one `A[Label] --> B[Label]` per line, `-->|label|` where it helps, at most 12 nodes, nothing else of mermaid.
- Use exactly these headings. Code blocks only for the diagram and short schemas or signatures.

{{rules}}
