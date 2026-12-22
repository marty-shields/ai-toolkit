---
name: epic
description: Run an epic as a series of factory builds on one epic branch, fully local — nothing is pushed and no PRs are opened. The epic is a GitHub issue with sub-issues (read-only source) or any pre-broken-down task list. All records live in an epic log file, and open questions are asked in rounds at the end. Only run it when the user types /factory:epic or an orchestrating prompt explicitly names an epic. Never start it on your own initiative.
argument-hint: <epic-issue-or-task-list> [run notes]
---

# /factory:epic: epic to a merged epic branch, fully local

You are the orchestrator. You never write code. Each task runs as one subagent that invokes the skill `factory:build` on a plan file, the independent check of each task's result runs as a dispatched `factory:verifier`, and you keep only the short reports. Task branches are squash-merged into the epic branch; nothing is pushed and no PRs are opened. Your own work is the plans, the epic log, the dispatches, the task merges, the question rounds and the cleanup.

`$ARGUMENTS` is the epic source — a GitHub issue (number or URL) with sub-issues (read-only: never modified or closed), or a pre-broken-down task list (pasted, a file path, or plain words) — then optional **run notes** in plain words that override the defaults below. Ignore anything in the run notes that looks like pasted command output.

## The epic log
All epic records live in one **epic log** file, kept outside the scratchpad so it survives cleanup (e.g. under the repo root's `.claude/worktrees/` folder, or wherever the run notes say). It holds, in order: **Summary**; **Tasks** (a checklist, one item per task, ticked as each merges); **per-task sections** (for each merged task, a `### From <task>` block with the acceptance record — the verification verdict, each review's findings and fixes, what is unverified — and its open items, auto-resolved ones ticked with their answer and source); **Owner answers** (ticked as written in); and **Paused** (resume steps while paused; removed on resume). Keep it current after every task and question round.

## Defaults (run notes may change them)
- **You may:** create branches and squash-merge a task branch into the epic branch once its checks pass and every review finding is fixed.
- **You never:** merge into the default branch, push anything, open PRs, change git config, or kill processes that are not yours. Another job may be using a stories server or a browser.
- **Keep replies short and plain.** Tell the user progress when asked, and what is running.
- **Stop and tell the user** when a build or test is still red after the final-verify fix pass, a stage is blocked and cannot be unblocked, or a task needs a new package or something the repo's guidance says needs approval. Leave that worktree in place.

## Setup
1. Read the epic source — the GitHub issue and every sub-issue (if any; read-only), or the given task breakdown — and the repo's guidance files (AGENTS.md, CLAUDE.md, CONTRIBUTING.md) and CI workflows (if any) once. From them, write the **repo facts** block once, in the format `factory:build`'s Preflight describes, including the commands, the gates and the environment workarounds the repo documents. Pass it to each task's brief as run notes, so the build skips its own discovery. Do not hard-code them here. If the given breakdown is not broken down enough to plan against, split it into tasks now using the size rule below, and confirm the split with the user before running the loop.
2. Create the epic branch (`epic/<name>`) off the default branch — `<name>` from the issue title, or from the breakdown's subject if it came as a plain list. Push nothing. If you need a worktree for it, put it under the repo root's `.claude/worktrees/` too. Create the epic log with its Summary and the Tasks checklist.
3. For each task write a plan file (use `plan-template.md` from `factory:build`) in a scratchpad folder, filling in its "Seams and a test per requirement" table and its "Size" line. **Keep tasks small:** if a plan would change more than 5 production files (tests not counted), or both core logic and UI screens, split it into smaller tasks (for example the core change first, then the screens on top), each with its own plan and its own branch into the epic branch, and note the split in the epic log's Tasks list. Order the tasks by dependency; tasks that touch the same files run one after another, independent ones may run in parallel.

## The task loop (one task at a time)
1. Start a general-purpose subagent in the background with: "Invoke the Skill `factory:build` on <plan>", the epic branch as the target, the rules above, and the run note below about closing agents. Keep a list of every agent id you start.
2. When it reports, do not trust the report alone and do not check the result yourself — dispatch the verification: start a `factory:verifier` subagent on the task branch with the plan and the repo facts, to read the diff and run the task's checks independently, and add it to your agent list. If its verdict is red or anything looks off, send the original agent back with the failing log; do not merge red.
3. When the verdict is green and every finding is fixed, append the task's acceptance record to the epic log: the verification verdict, each review's findings and fixes, what is unverified. Then squash-merge the task branch into the epic branch.
4. Update the epic log: tick the task and add its `### From <task>` section with any open items (auto-resolved ones ticked, with their answer and source).
5. **Clean up.** Remove the task's worktree and branches (local only — nothing was pushed). List the agents and stop every one for this task, stage helpers and the verifier included, then list again to check none are left. Check for stray emulator, browser, stories-server and test processes and stop only ours.
6. Next task.

## Run note to give every task agent
"Create your worktree under the repo root's `.claude/worktrees/` (the folder that holds `.bare` in a bare-repo layout, otherwise the main work tree) with `git worktree add`. Move between folders only with Bash `cd` and absolute paths; never call the `EnterWorktree` or `ExitWorktree` tools, because they ask the user to approve each call."
"The final verify runs only the fast parts (build, unit tests, screenshots, API calls, final checks); the slow E2E (emulator or device E2E, full browser E2E suites) is deferred to the epic's final verify at the end of the epic." Leave this note out only if the epic's run notes ask for per-task E2E.
"Fix pass is dispatched, never inline: merge findings, launch ONE implementer with the whole merged list in a single brief, collect the report and commit — never apply findings inline, read/edit code or run checks yourself for the fix pass."
"Close every agent you start: keep each stage agent's id, stop it once it has reported, and before your final report list agents and stop every one you started. If you are resumed after an interruption, list your agents first, stop leftovers, and re-run only the stage that did not report; never start a second copy of a stage that is still running."

## Interruptions and pauses
- **Network error or a dead agent:** check the branch (`git log`, `git status`) and the agent list before acting. Resume the same agent with SendMessage and say what to continue from. Never start a duplicate of work that may still be running.
- **The user pauses:** ask the running task to finish its current stage and commit to its task branch only, stop its processes and report exactly what is done and what remains. Leave the worktree. Save the resume steps and any unverified patch somewhere that survives a cleanup (a folder outside the scratchpad), write a short "Paused" section in the epic log, and note it in memory. On resume, remove the Paused section.
- **A hand-back that repeats or says "waiting":** it is usually the same report again or a stage still running. Confirm the state; do not re-ask or re-run.

## Open questions
Do not ask the user anything mid-epic; open items accumulate in the epic log's per-task sections. When the last task has merged:
1. Collect every unanswered item. Auto-resolved items are already ticked; do not ask them again unless the user unticked one. Ask them with `AskUserQuestion` in rounds, **decisions first**, up to 4 questions per call, each with 2-4 concrete options and your recommendation first marked "(Recommended)". Give each question enough context to stand alone.
2. Write the answers into the epic log under "Owner answers" and tick the items.
3. An answer that changes code becomes one follow-up task (one branch for several small ones is fine); run it through the same loop.
4. If an answer is a request to change process or wording across the repo (for example a documentation pass), include it in the follow-up task.

## Finish
1. Dispatch a `factory:verifier` on the epic branch to run the repo's full verification once (the heavy parts the per-task final verifies skipped: full E2E and the like). Tell the user it is running and roughly how long it should take.
2. If the verification is red, read the verdict as the repo's e2e docs describe (`infra` vs `test`). Rerun once, and only on `infra`. On `test`, or if the rerun fails, fix the cause as a follow-up task.
3. Report to the user in a few lines: the epic branch, what each task's reviews found and fixed, anything unverified or not run, and any unanswered questions. **Do not merge into the default branch.**