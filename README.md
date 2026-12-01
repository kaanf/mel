# Mel

A native macOS app that turns a plain-language idea into a build-ready spec, written by the coding agent already installed on the user's Mac (Claude Code in the MVP) on the user's own account.

You write what you want in one box. Mel asks a few questions, writes the files one at a time, and shows them as a plan you can change in your own words. The output is plain Markdown in the project folder: a project spec written once, then one spec per feature:

```
specs/
├── project/              the project spec (New project)
│   ├── PRODUCT.md        problem, users, scope
│   ├── ARCHITECTURE.md   stack, modules, data, API, rules
│   ├── EXPERIENCE.md     navigation, screens, visual direction
│   ├── DECISIONS.md      lasting decisions
│   └── FEATURES.md       the features in build order, with state
└── <feature>/            one spec per feature (Feature, Technical change, Quick fix)
    ├── REQUIREMENTS.md   stories + acceptance criteria
    ├── ARCHITECTURE.md   this feature's changes only
    ├── TASKS.md          tasks, each linked to criteria and a check
    ├── SPEC.md           one short spec (Quick fix only)
    └── DECISIONS.md      every answer and change, with its reason
```

Mel then builds each task with Claude Code and, when a feature is merged, updates the project spec.

## Status

Where things stand: [docs/ROADMAP.md](docs/ROADMAP.md) › Status. What changed for users: [CHANGELOG.md](CHANGELOG.md).

## Documents

| File | What it holds |
|---|---|
| [docs/PRODUCT.md](docs/PRODUCT.md) | Problem, users, principles, MVP scope and non-goals |
| [docs/V2.md](docs/V2.md) | The simplified flow and its two product rules (§0) |
| [docs/V3.md](docs/V3.md) | The project spec and one spec per feature |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | User stories with numbered EARS acceptance criteria |
| [docs/UI.md](docs/UI.md) | The drawn screens (`docs/design/v2/`) mapped to views, and what differs |
| [docs/DESIGN.md](docs/DESIGN.md) | Architecture, modules, data model, the board's pipeline, persistence |
| [docs/AGENT-INTEGRATION.md](docs/AGENT-INTEGRATION.md) | How the app detects, runs, streams and recovers Claude Code |
| [docs/research/CLAUDE-CODE-CLI.md](docs/research/CLAUDE-CODE-CLI.md) | Claude Code CLI behavior verified on 2.1.311, with real recorded fixtures |
| [docs/SPEC-FORMAT.md](docs/SPEC-FORMAT.md) | The Markdown contract for the generated files |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Waves, gates and status |
| [docs/OPEN-QUESTIONS.md](docs/OPEN-QUESTIONS.md) | Decisions still to make, with a recommended default for each |
| [CLAUDE.md](CLAUDE.md) | Conventions for coding agents working in this repo |

## Source

Design canvas: https://claude.ai/artifact/EoySYJYRhntvx3G6u19EFd (copy in `docs/design/v2/`; read `FLOW.md` first).

## Tech stack (summary)

Swift 6 · SwiftUI · Observation · Swift Concurrency · Foundation `Process` · Swift Testing. macOS 26+. Distributed as a signed, notarized DMG (not the Mac App Store), because the app must launch user-installed CLIs. Details in [docs/DESIGN.md](docs/DESIGN.md).
