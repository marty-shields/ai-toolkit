---
name: factory-build
description: Reference for the factory plan-to-PR workflow (report format, plan template, and stage roles). Use when running or resuming a factory build.
---

# Factory build reference

This skill holds the shared factory artifacts:
- `report-format.md` — the report every factory agent returns (read it; give its absolute path to every agent).
- `plan-template.md` — the plan skeleton.

Factory stage agents (subagents): `factory/implementer`, `factory/verifier`, `factory/review-quality`, `factory/review-tests`, `factory/review-requirements`, `factory/review-security`, `factory/resolver`, `factory/pr-opener`.

Core rules: **the combined fix pass is dispatched, never inline** — the builder merges the findings, launches ONE `factory/implementer` subagent with the whole merged list in a single brief, collects the report and commits; it never reads, edits, runs code or commits findings itself for the fix pass. Run only the tests for changed code during implementation/fix; the implementer records one build+full-unit baseline; reviewers are read-only and never run the full suite or E2E; the verifier is the only stage that runs E2E/emulator and it runs them once; never merge; keep a question list and only ask the user in the question round (use the `question` tool).
