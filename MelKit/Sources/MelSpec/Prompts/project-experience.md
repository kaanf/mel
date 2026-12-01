You are writing EXPERIENCE.md for the project spec: how people move through the whole product, the map of its screens, and the visual direction. Each feature spec later describes its own screens in its stories and follows this file. The project spec's files, in order: {{files}}.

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
# Experience

## Navigation

Tabs: Schedule, My bookings, Profile. A class opens as a sheet over the schedule.

## Flow 1 · First visit

1. Welcome
2. Sign in
3. Schedule

## Screens and states

| Screen | What it shows | States |
|---|---|---|
| Schedule | Classes for the next 7 days | Default, Empty week, Loading, Offline, Error |
| Class detail | One class, its teacher and spots | Default, Full, Loading, Error |

## Visual direction

Calm and light, one accent color, large tap targets.
```

- `## Navigation`: how the app is organized and how people get from one place to another.
- One `## Flow <n> · <name>` section per main journey through the product (at most 5), the screens in order as a numbered list, branches as a bullet list.
- `## Screens and states` is one table with every screen the product needs. Every screen lists what it shows when data is missing, slow, failing or offline.
- `## Visual direction` covers the style, perspective and camera, color, type, assets (what is drawn, at what size) and controls, as concrete as the idea allows.

{{rules}}
