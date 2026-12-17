# core/factory — harness-neutral factory

This is the single source of truth the harness adapters render. The agent bodies, workflow specs and policy file carry no harness-specific frontmatter, tool names or paths, so any harness can render them. The two byte-identical templates are the one intentional exception: they must stay byte-identical to the Claude plugin copies, and one section of `report-format.md` keeps its Claude phrasing. The Claude plugin (`plugins/factory/`) and the OpenCode adapter (`adapters/opencode/`) both derive from it (the Claude plugin is currently maintained in place; the drift guard in `scripts/check-sync.sh` keeps the two report/plan templates byte-identical).

## What lives here
- `report-format.md` — the short report every factory agent returns. Byte-identical to `plugins/factory/skills/build/report-format.md` (the Claude copy). Do not edit one without the other; `scripts/check-sync.sh` diffs them.
- `plan-template.md` — the plan skeleton. Same rule as report-format.
- `agents/<name>.body.md` — the prompt body (no frontmatter, no harness-specific tool names) for the 8 stages (neutral tool names only: no harness tool-name references): implementer, verifier, review-quality, review-tests, review-requirements, review-security, resolver, pr-opener. The two review stages are self-contained (no dependency on any built-in review skill).
- `workflow/build.md` — the harness-neutral build workflow: stages, guarantees, the question-list/resolver rules, the question round and the finish.
- `workflow/epic.md` — the harness-neutral epic workflow: setup, the task loop, interruptions/pauses, open questions, finish.
- `policy/slow-checks.json` — the canonical E2E/emulator guard rule set (readers, prefixes, not-a-run regex, slow-check regexes with flags, the agent-prefix rule and the allowed roles). Every harness port embeds these patterns.

## Contract
- Stage names (8): `implementer`, `verifier`, `review-quality`, `review-tests`, `review-requirements`, `review-security`, `resolver`, `pr-opener`.
- Every agent ends with a report in `report-format.md`.
- Guarantees: no sleep polling; one verify tier runs once; E2E/emulator only at the final verify (enforced by the harness guard); no silent skips (a review that did not run says so in the PR); the combined fix pass is dispatched as an implementer stage with the merged findings in one brief and never applied inline by the builder; the orchestrator never does stage work — every stage is dispatched as a subagent, and the main agent's own work is orchestration only; a question list is kept and asked only in the question round after the PR is open.
- Pre-flight and guarantees are harness-neutral; harness-specific mechanics (subagents, backgrounding, questions, guard) live in the adapters.

## Keeping it in sync
`scripts/check-sync.sh` verifies: the templates match the Claude copies; each adapter contains all 8 agents and report-format; the guard patterns in the Claude python hook and the OpenCode JS plugin match this policy file; adapter files carry no Claude-specific harness references; the plugin contract holds; and Claude-only tooling is marked as such.
