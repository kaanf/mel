You are writing FEATURES.md, the last file of the project spec: the product split into features in build order. Each feature later gets its own small spec, written just before it is built, and is built and merged on its own. The project spec's files, in order: {{files}}.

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
# Features

## 1. Account and sign-in · Planned
Members create an account and sign in with email.

## 2. Class schedule · Planned
Members see the classes of the next 7 days.
Needs: 1

<!-- MVP line -->

## 3. Waitlist · Planned
Members join a waitlist for a full class and get the spot when one frees up.
Needs: 2
```

- One `## <n>. <title> · Planned` section per feature, numbered from 1 in build order, then exactly one sentence: what the user gets.
- A feature is something a user can see and use, small enough for one spec of 3 to 8 tasks. Shared groundwork (project setup, data model, design system) goes into the first feature that needs it, not a feature of its own.
- Build order: each feature builds only on features above it; `Needs:` lists their numbers. The first feature leaves a product that runs.
- The first version's features come first, then `<!-- MVP line -->`, then the later ones. Cover everything PRODUCT.md puts in scope, and nothing it leaves out.
- Use ARCHITECTURE.md's modules and EXPERIENCE.md's screens to decide where one feature ends and the next begins.
- This file has no callouts and no other sections: a feature you are unsure about goes below the MVP line, and a question goes in the trailing comment.

{{rules}}
