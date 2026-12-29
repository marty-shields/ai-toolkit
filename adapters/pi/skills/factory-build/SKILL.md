---
name: factory-build
description: Reference for the factory plan-to-PR workflow (report format, plan template, and stage roles). Use when running or resuming a factory build.
---

# Factory build reference

This skill holds the shared factory artifacts:
- `report-format.md` — the report every factory agent returns (read it; give its absolute path to every agent).
- `plan-template.md` — the plan skeleton.

Factory stage agents (dispatched with the `factory-subagent` tool): `factory/implementer`, `factory/verifier`, `factory/review-quality`, `factory/review-tests`, `factory/review-requirements`, `factory/review-security`, `factory/resolver`, `factory/pr-opener`. The build flow itself runs from the `factory/builder` agent (dispatched by the epic flow) or from the `/factory-build` prompt (interactive runs).

Core rules: **the orchestrator never does stage work — every stage is a dispatched process** — implement, the four reviews, the fix pass, the final verify, resolve and PR are all launched with the `factory-subagent` tool (each call blocks until the stage exits and returns its report); never do any of that work inline, never read/edit/run code or review on a stage's behalf, never apply findings inline. The orchestrator merges the findings, dispatches, collects the report and commits, and never opens a PR, runs a review, fixes, verifies or resolves anything itself. Its own work is orchestration only: preflight (plan, repo facts, worktree, commit identity), the worktree commits around the implement and fix-pass stages, and the question round. **The combined fix pass is dispatched, never inline** — the orchestrator merges the findings, dispatches ONE `factory/implementer` with the whole merged list in a single brief, collects the report and commits; it never reads, edits, runs code or commits findings itself for the fix pass. Run only the tests for changed code during implementation/fix; the implementer records one build+full-unit baseline; reviewers are read-only and never run the full suite or E2E; the verifier is the only stage that runs E2E/emulator and it runs them once; never merge; keep a question list and only ask the user in the question round (directly in the conversation; headless runs leave items unchecked and say so).