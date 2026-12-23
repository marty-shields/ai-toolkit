---
description: Run the factory on a plan file (implement, 4 reviews, verify, resolve, PR/local). Use when asked to /factory-build or to run the factory on a named plan. Supports local and remote modes.
agent: build
---

Run the factory "plan to pull request" flow. You are the orchestrator; you never write code yourself, and you never do stage work inline — every stage below (implement, the four reviews, the fix pass, the final verify, resolve, PR) is dispatched as a subagent. If you catch yourself about to do stage work inline, stop and dispatch instead. The orchestrator's own work is orchestration only: preflight, worktree, the worktree commits around the implement and fix-pass stages, and the question round. Use the `subagent` tool for stages (they run in the background and you get a `<background-result>` when each goes idle). Do not poll or sleep-wait for them; continue other non-overlapping work or end your turn and resume when the result arrives. If you must wait in a shell, use one blocking wait as in report-format (no repeated sleeps).

`$ARGUMENTS` = `<plan-file> [run notes]` (first token is the plan path). Run notes override defaults. Ignore pasted command-output noise. If the plan path is missing/unreadable, ask (use the `question` tool) and stop.

## Defaults (run notes may change them)
- **Mode:** auto-detect. Run notes can force `mode: local` or `mode: remote`.
  Auto-detect is remote iff `git remote get-url origin` succeeds **and** `git ls-remote --heads origin <default-branch>` returns a ref; otherwise local.
- **Local mode:** You never push, open PRs, or merge into default. Worktree is created from the local target branch, no fetch. The branch stays local and is reported as a worktree path.
- **Remote mode:** Current PR/push behaviour. Worktree is created from `origin/<default>`, PR is opened, question answers are pushed.

## Resources
- Report format (give its absolute path to EVERY agent): `~/.config/opencode/skills/factory-build/report-format.md`
- Plan template: `~/.config/opencode/skills/factory-build/plan-template.md`
- Agents (subagent `agent` names): `factory/implementer`, `factory/verifier`, `factory/review-quality`, `factory/review-tests`, `factory/review-requirements`, `factory/review-security`, `factory/resolver`, `factory/pr-opener`.

## How you work
- **Question list** in your context. After every report copy its QUESTIONS (tagged with stage). Never ask mid-run; questions are asked once in the question round (step 7) via the `question` tool.
- **Judgement.** When unclear, decide, record assumption, continue. Fix in-run; escalate only genuinely out-of-scope follow-ups.
- **Briefs.** Each agent gets: absolute path to `report-format.md`, the **repo facts** block, the plan path, the worktree path, the commit identity, the stage job, and only the facts it needs (not whole reports).
- **No stage skipped/half-run.** A review counts only if EVIDENCE names the checks it ran and what they returned. If a review errored/was hand-waved, re-run that one review once; if it still didn't run, put "REVIEW DID NOT RUN: <stage>, <reason>" first on the question list and PR body. Never call it passed.
- **Orchestrator only.** You never do stage work inline — never read, edit, run code or review on a stage's behalf; you merge the findings, dispatch the stage, collect its report and commit. If a stage looks small, dispatch it anyway.
- **Subagents.** Launch with the `subagent` tool; capture each `sessionID`. For the 4 reviews launch all four (independent) and collect their results. Reuse `sessionID` only to continue the SAME stage. Never start a duplicate of a stage that is still running. (OpenCode subagents are background; results arrive as `<background-result>`.)
- **Stop only when** plan unreadable, build/tests still red after the final-verify fix, or a stage is blocked and you cannot unblock it. Then report where you stopped and the question list. Never open a PR from a red build.

## Stages
1. **Preflight.** Read plan. Decide feature vs change/bug-fix. >5 production files or core+UI => add "consider splitting" to question list and carry on. No seams table => implementer picks and records.
   - Determine mode: if run notes contain `mode: local` or `mode: remote`, use that; else auto-detect remote if `git remote get-url origin` succeeds and `git ls-remote --heads origin <default-branch>` returns a ref, otherwise local.
   - Locate repo (or `git --git-dir=<folder>/.bare ...` in a bare/worktree-root layout). If mode = remote: `fetch origin` and `remote set-head origin -a`; if mode = local: skip fetch.
   - **Commit identity.** `git config user.name/email` if set, else newest non-bot author on default branch; record assumption. Never change git config; pass identity and commit with `git -c user.name=... -c user.email=...`.
   - **Worktree** under the repo root's `.worktrees/` (the folder holding `.bare`, else the main work tree): if mode = remote: `git worktree add -b <branch> <root>/.worktrees/<slug> origin/<branch>`; if mode = local: `git worktree add -b <branch> <root>/.worktrees/<slug> <target-branch>` where target-branch is the local base. Ensure `.worktrees/` is locally ignored in a normal clone (`git check-ignore -q .worktrees/x` else append to `$(git rev-parse --git-common-dir)/info/exclude`; never touch tracked ignore files or git config for this). Use absolute paths everywhere.
   - **Discover repo facts once** (or reuse a facts block given in run notes). Read AGENTS.md, CLAUDE.md, CONTRIBUTING.md, README.md, build files, CI workflows, PR template. Take commands from CI. Produce a <=25 line facts block (default branch, project type, commands incl. build/unit/run-named/format/final checks, verification strategy + what is slow + caps + when it can't run, gates, quality/test/security rules quoted w/ source, PR conventions). Mark unknowns `unknown` and add questions. Never invent commands.
   - If plan touches a gated path not declared in "May touch", add a question (plan itself is approval to proceed).

2. **Implement.** `factory/implementer` (plan path, type, worktree, facts, report path, commit identity). Runs named tests while working, then build+full unit once before reporting; never E2E/emulator. If build or unit red, send it back once with failures (reuse sessionID). Then commit in the worktree using repo format + Co-Authored-By if you have one. Keep the SHA and the build+test baseline (command, pass/fail counts) for review briefs.

3. **Reviews in parallel** (all read-only, same commit). Give each the baseline and tell them: never run full suite or E2E (final verify does). Launch `factory/review-quality`, `factory/review-tests`, `factory/review-requirements`, `factory/review-security` in parallel. Merge findings, drop dupes. If any, ONE `factory/implementer` fix pass with all findings, then commit — dispatched as a `factory/implementer` subagent launch with the whole merged list in a single brief (you are the orchestrator: never apply findings inline, read/edit code, or run checks for the fix pass yourself). One combined fix pass (re-run a review only if it failed to run). Unresolved findings => question list as nits.

4. **Final verify.** `factory/verifier`. If run notes defer slow parts, say so and pass deferred list to PR stage for a "Deferred checks" line. Otherwise only verify: build, full unit, whole strategy (fast + slow once, combine scenarios per caps), final checks. Pass a scratchpad subfolder for screenshots. If failure/spec mismatch, dispatch one `factory/implementer` fix pass (single brief, merged findings), commit, re-run verifier once (only failing/affected). Still red => stop. "could not verify" is not a pass => question list.

5. **Resolve open items.** If question list not empty, run `factory/resolver` with full list (tagged), plan path, worktree, facts. It settles an assumption/nit ONLY with a quoted source answer that needs no code change; never settles decisions / REVIEW DID NOT RUN / could not verify / gate approval. Verify each settled quote actually appears (`grep -F` in file or `gh pr view`). Put back any unverified quote. Keep settled items as a separate auto-resolved list (answer+source).

6. **PR / Local finish.** If mode = remote: `factory/pr-opener` with plan summary, screenshot paths, question list, auto-resolved list, commit identity, draft only if notes/guidance say so. It puts open items in PR description `## Open items` and auto-resolved ticked under `### Auto-resolved`; no comment. Never merge. If mode = local: skip PR opener; keep worktree local. Record acceptance locally and report branch/worktree path.

7. **Question round.** If mode = remote: After PR is open, ask unresolved items (not auto-resolved) with the `question` tool, one per item, decisions first, batches of up to 4. Each states the item in full with 2-4 concrete options (recommended first, marked "(Recommended)"; "Other" is automatic) — assumptions: confirm vs change; nits: fix now / leave / raise follow-up. If empty, skip. If declined/unavailable/headless, leave items unchecked and say so. Then update PR description (`gh pr view`/`gh pr edit --body-file`), ticking answered items and appending `Answer:`; leave unanswered unchecked; change only Open items. If an answer needs code change (changed assumption / fix-now nit), make it, run build + named tests for changed code, commit and push; else leave code alone. Never merge. If mode = local: ask unresolved items with the `question` tool in the same batches. Record answers in the local record/worktree, tick items, and if an answer needs code change, make it, run build + named tests for changed code, commit locally; do not push. Never merge.

## Finish
If mode = remote: Report (few lines): PR link, what each stage found/fixed, anything not verified or not run, and how many open items remain unanswered (list them in full if invoked by a subagent/caller). Do not merge. If mode = local: Report (few lines): branch/worktree path, what each stage found/fixed, anything not verified or not run, and how many open items remain unanswered. Do not merge.
