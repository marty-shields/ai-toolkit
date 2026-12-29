# Plan: <goal in a few words>

Type: feature | change | bug fix
Repo: <repo root path>
Date: <YYYY-MM-DD>
Source prompt: <the user's original prompt, verbatim, in quotes>

## Why
<The problem or need, who it is for, and what success looks like. From the user's answers — not invented.>

## What was decided (don't reopen)
- <Decision 1 — with the user's answer, e.g. "Use SQLite, not Postgres (user chose, round 2)">
- <Decision 2>

## Already true in the code (checked; don't redo)
- <Fact 1, with file path and symbol>
- <Fact 2>

## Requirements
Each is checked against the finished work, so make them testable.
1. <Behaviour 1>
2. <Behaviour 2>

## Seams and a test per requirement
Where each requirement is tested, agreed before coding so the tests sit at the right level. A seam is the public entry point a test drives: a service or store method, an endpoint, a view model, a component, a CLI command. Prefer the lowest seam that shows the behaviour; use E2E only for what nothing lower can show.

| Req | Seam (type and method, endpoint or screen, CLI command) | Test (file and name, new or existing) |
|---|---|---|
| 1 | <e.g. `FoodStore.SearchAsync`> | <e.g. `tests/FoodStoreTests.cs` `search_puts_favourites_first` (new)> |

## Implementation steps
Ordered, each small enough to verify on its own. Skip any step already covered by "Already true in the code".
1. <Step 1 — file(s) and what changes>
2. <Step 2>

## Bug reproduction (bug fixes only)
<Steps and what happens now versus what should happen. The first test must fail for this reason.>

## Out of scope
- <What not to touch, explicitly, per the user's answers.>

## Size
Production files expected to change: <number>. If it is more than 5, or the plan changes both core logic and UI, split it into smaller plans and note the split here.

## Specification for screens (UI changes only)
For each changed screen: what it shows, in which states (empty, filled, error), and light and dark if it matters. Attach a wireframe path or link if there is one.

## Open questions
Questions the user did not settle, each with a recommended default so the executor can proceed without asking. Empty is the goal — if this list is long, go back to Phase 1.
- <Question — recommended default: ...>

## Done means
- <Observable result: tests pass, behaviour matches the spec, screen matches the spec.>
