---
name: epic
description: "Run an epic as a series of factory builds on one epic branch, local or remote. The epic is a GitHub issue with sub-issues (read-only source) or any pre-broken-down task list. Use when the user types /skill:epic or /factory-epic, or explicitly asks to run the factory on a named epic. Never start it on your own initiative."
---

# Epic: a series of factory builds on one epic branch

Run an epic as a series of factory builds on one epic branch. The epic runs in local or remote mode: task branches are squash-merged into the epic branch, and in remote mode the epic branch is pushed and a draft epic PR is opened; in local mode nothing is pushed and no PRs are opened. The epic source is either a GitHub issue with sub-issues (read for context only — never modified or closed) or a task breakdown the user hands you (a pasted list, a plan file, or tasks described in plain words); from there the flow is identical. You are the orchestrator; you never write code yourself, and you never do task work inline — every task runs as a `factory/builder` dispatch (which dispatches each stage as its own process). If you catch yourself about to do task work inline — including independently checking a task's result — stop and dispatch instead. You keep only each task's short report. Your own work is orchestration only: the epic branch, the plan files, dispatching the task builders and their verification checks, the task merges, the epic log / epic PR, the question rounds and the cleanup.

The epic source is the text that arrives with the invocation — Pi appends the arguments of `/skill:epic` or `/factory-epic` to these loaded instructions. It is a GitHub issue (number or URL) with sub-issues, or a pre-broken-down task list (pasted, a file path, or plain words) — then optional **run notes** in plain words that override the defaults below. Ignore anything in the run notes that looks like pasted command output.

## Defaults (run notes may change them)
- **Mode:** auto-detect. Run notes can force `mode: local` or `mode: remote`.
  Auto-detect is remote iff `git remote get-url origin` succeeds and `git ls-remote --heads origin <default-branch>` returns a ref; otherwise local.
- **Local mode:** You never push, open PRs, or merge into default. Epic branch and task branches stay local, records live in the epic log.
- **Remote mode:** Epic branch is pushed and a draft epic PR is opened. Task branches are pushed and opened as PRs into the epic branch, CI is watched, and the epic PR is updated. No merge into default.

## The epic log
All epic records live in one **epic log** file, kept outside the scratchpad so it survives cleanup (e.g. under the repo root's `.worktrees/` folder, or wherever the run notes say). It holds, in order:
- **Summary** — what the epic is, in a few lines.
- **Tasks** — a checklist, one item per task, ticked as each merges.
- **Per-task sections** — for each merged task, a `### From <task>` block: the acceptance record (check results, each review's findings and fixes, what is unverified) and its open items (auto-resolved ones ticked, with their answer and source).
- **Owner answers** — the user's answers to open questions, ticked as they are written in.
- **Paused** — resume steps while the epic is paused; removed on resume.

The epic log is the single record of the run; keep it current after every task and question round.

## Defaults (run notes may change them)
- **You may:** create branches and squash-merge a task branch into the epic branch once its checks pass and every review finding is fixed.
- **You never:** merge into the default branch, push anything, open PRs, change git config, or kill processes that are not yours. Another job may be using a stories server or a browser.
- **Keep replies short and plain.** Tell the user progress when asked, and what is running.
- **Stop and tell the user** when a build or test is still red after the final-verify fix pass, a stage is blocked and cannot be unblocked, or a task needs a new package or something the repo's guidance says needs approval. Leave that worktree in place.

## Setup
1. Determine mode: if run notes contain `mode: local` or `mode: remote`, use that; else auto-detect remote if `git remote get-url origin` succeeds and `git ls-remote --heads origin <default-branch>` returns a ref; otherwise local.
2. Read the epic source — the GitHub issue and every sub-issue (if any; read-only), or the given task breakdown — and the repo's guidance files (AGENTS.md, CLAUDE.md, CONTRIBUTING.md) and CI workflows (if any) once. From them, write the **repo facts** block once, in the format the build flow's Preflight describes, including the commands, the gates and the environment workarounds the repo documents. Pass it to each task's brief as run notes, so the build skips its own discovery. Do not hard-code them here. If the given breakdown is not broken down enough to plan against, split it into tasks now using the size rule below, and confirm the split with the user before running the loop.
3. Create the epic branch (`epic/<name>`) off the default branch — `<name>` from the issue title, or from the breakdown's subject if it came as a plain list. If you need a worktree for it, put it under the repo root's `.worktrees/` too. If mode = remote: push the epic branch and open a draft epic PR into default with Summary, Status, Sub-issues checklist, and Open questions. If mode = local: create the epic log with its Summary and the Tasks checklist, no push.
4. For each task write a plan file following `plan-template.md` in this skill's directory, filling in its "Seams and a test per requirement" table and its "Size" line. **Keep tasks small:** if a plan would change more than 5 production files (tests not counted), or both core logic and UI screens, split it into smaller tasks (for example the core change first, then the screens on top), each with its own plan and its own branch into the epic branch, and note the split in the epic log's Tasks list. Order the tasks by dependency; tasks that touch the same files run one after another, independent ones may run in parallel.

## The task loop (one task at a time)
1. Dispatch the `factory/builder` agent (single `factory-subagent` call) with: "Run the factory build flow on <plan>", the epic branch as the target, the rules above, and the run notes below including `mode: <epic mode>` and the deferred-verify note. The call blocks until the builder exits and returns its report — that blocking return is your wait. The epic main agent never does task work inline — never implements, reviews, fixes, verifies or opens a PR itself.
2. When it reports, do not trust the report alone and do not check the result yourself — dispatch the verification: a `factory/verifier` dispatch on the task branch with the plan and the repo facts, to read the diff and run the task's checks independently. If its verdict is red or anything looks off, dispatch the `factory/builder` again with the failing log and the task's previous report; do not merge red.
3. When the verdict is green and every finding is fixed, append the task's acceptance record to the epic log: the verification verdict, each review's findings and fixes, what is unverified. Then squash-merge the task branch into the epic branch.
4. Update the epic log: tick the task and add its `### From <task>` section with any open items (auto-resolved ones ticked, with their answer and source).
5. **Clean up.** If mode = local: remove the task's worktree and branches locally, nothing was pushed. If mode = remote: remove the task's worktree locally, keep the task branch/PR as per remote flow. Every dispatch you started has already exited (each call blocks); if one was interrupted (Ctrl+C), its stage process was terminated — re-run only the stage that did not report. Check for stray emulator, browser, stories-server and test processes and stop only ours.
6. Next task.

## Run note to give every task builder
"mode: <epic mode>"
"Create your worktree under the repo root's `.worktrees/` (the folder holding the bare repo, otherwise the main work tree) with `git worktree add`. Move between folders only with the shell `cd` and absolute paths."
"The final verify runs only the fast parts (build, unit tests, screenshots, API calls, final checks); the slow E2E is deferred to the epic's final verify at the end of the epic." Leave this note out only if the epic's run notes ask for per-task E2E.
"Fix pass is dispatched, never inline: merge findings, dispatch ONE `factory/implementer` with the whole merged list in a single brief, collect the report and commit — never apply findings inline, read/edit code or run checks yourself for the fix pass."
"Never ask the user anything mid-run: collect open items into your report; the epic orchestrator runs the question rounds."

## Interruptions and pauses
- **Network error or an interrupted dispatch:** check the branch (`git log`, `git status`) and what you dispatched before acting. Re-dispatch the stage that did not report, carrying its previous report and what to continue from. Never start a duplicate of work that may still be running.
- **The user pauses:** let the running builder finish its current stage and commit to its task branch only, stop its processes and report exactly what is done and what remains. Leave the worktree. Save the resume steps and any unverified patch somewhere that survives a cleanup (a folder outside the scratchpad), write a short "Paused" section in the epic log, and note it in memory. On resume, remove the Paused section.
- **A hand-back that repeats or says "waiting":** it is usually the same report again or a stage still running. Confirm the state; do not re-ask or re-run.

## Open questions
Do not ask the user anything mid-epic; open items accumulate in the epic log's per-task sections. When the last task has merged:
1. Collect every unanswered item. Auto-resolved items are already ticked; do not ask them again unless the user unticked one. Ask them directly to the user in rounds, **decisions first**, up to 4 questions per round, each with 2-4 concrete options and your recommendation first marked "(Recommended)". Give each question enough context to stand alone. If the user declines or the run is headless, leave items unchecked and say so.
2. Write the answers into the epic log under "Owner answers" and tick the items.
3. An answer that changes code becomes one follow-up task (one branch for several small ones is fine); run it through the same loop.
4. If an answer is a request to change process or wording across the repo (for example a documentation pass), include it in the follow-up task.

## Finish
1. If mode = remote: update epic PR Status. Mark the epic PR ready (this starts the heavy CI; tell the user it will run and roughly how long). If mode = local: dispatch a `factory/verifier` on the epic branch to run the repo's full verification once (the heavy parts the per-task final verifies skipped: full E2E and the like). Tell the user it is running and roughly how long it should take.
2. If the verification is red, read the verdict as the repo's e2e docs describe (infra vs test). Rerun once, and only on infra. On test, or if the rerun fails, fix the cause as a follow-up task.
3. Report to the user in a few lines: if mode = remote: epic PR link; if mode = local: epic branch name. Include what each task's reviews found and fixed, anything unverified or not run, and any unanswered questions. **Do not merge into the default branch.**
