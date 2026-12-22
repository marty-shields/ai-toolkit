# Factory epic workflow

Harness-neutral spec for running a whole epic as a series of factory builds on one epic branch, fully local. The epic source is either a GitHub issue with sub-issues (read for context only — never modified or closed) or a task breakdown the user hands over (a pasted list, a plan file, or tasks described in plain words); from there the flow is identical. Nothing is pushed and no pull requests are opened during an epic. The harness provides the subagent/launch, question/ask and shell primitives; this spec describes the stages, the guarantees and the rules every epic run keeps.

**The role of the main agent is an orchestrator — never a worker.** Every task runs as a subagent that invokes the build flow, every stage the build flow names runs inside that task's dispatch, and even the independent check of a task's result is a dispatched verifier — never inline work. The epic main agent never does task work itself — never implements, reviews, fixes, verifies, resolves or opens a PR. If it finds itself about to do task work inline, it stops and dispatches instead. Its own work is orchestration only: the epic branch, the plan files, dispatching the task agents and their verification checks, the task merges, the epic log, the question rounds and the cleanup.

## The epic log
All epic records live in one **epic log** file, kept outside the scratchpad so it survives cleanup. It holds, in order:
- **Summary** — what the epic is, in a few lines.
- **Tasks** — a checklist, one item per task, ticked as each merges.
- **Per-task sections** — for each merged task, a `### From <task>` block: the acceptance record (verification verdict, each review's findings and fixes, what is unverified) and its open items (auto-resolved ones ticked, with their answer and source).
- **Owner answers** — the user's answers to open questions, ticked as they are written in.
- **Paused** — resume steps while the epic is paused; removed on resume.

The epic log is the single record of the run; keep it current after every task and question round.

## Setup
1. Read the epic source — the GitHub issue and every sub-issue (if any; read-only), or the given task breakdown — plus the repo's guidance files and CI workflows (if any) once. From them, write the **repo facts** block once (the format the build workflow's Preflight describes), including the commands and the environment workarounds the repo documents. Pass it to each task's brief as run notes so the build skips its own discovery. Do not hard-code them here. If the given breakdown is not broken down enough to plan against, split it into tasks now using the size rule below, and confirm the split with the user before running the loop.
2. Create the epic branch (`epic/<name>`) off the default branch — the name from the issue title, or from the breakdown's subject if it came as a plain list. Push nothing. If a worktree is needed for it, put it under the repo root's `.worktrees/` too. Create the epic log with its Summary and the Tasks checklist.
3. For each task, write a plan file (from the plan template) in a scratchpad folder, filling in its "Seams and a test per requirement" table and its "Size" line. **Keep tasks small:** if a plan would change more than 5 production files (tests not counted), or both core logic and UI screens, split it into smaller tasks, each with its own plan and its own branch into the epic branch, and note the split in the epic log's Tasks list. Order the tasks by dependency; tasks that touch the same files run one after another; independent ones may run in parallel.

## The task loop (one task at a time)
1. Start a task subagent (a general-purpose subagent) in the background with: "Run the factory build workflow on <plan>", the epic branch as the target, the rules above, and the run notes below. Keep a list of every agent you start.
2. When it reports, do not trust the report alone and do not check the result yourself — dispatch the verification: start a verifier subagent on the task branch with the plan and the repo facts, to read the diff and run the task's checks independently, and add it to your agent list. If its verdict is red or anything looks off, send the original agent back with the failing log (reuse its identity); do not merge red.
3. When the verdict is green and every finding is fixed, append the task's acceptance record to the epic log: the verification verdict, each review's findings and fixes, what is unverified. Then squash-merge the task branch into the epic branch.
4. Update the epic log: tick the task and add its `### From <task>` section with any open items (auto-resolved ones ticked, with their answer and source).
5. **Clean up.** Remove the task's worktree and branches (local only — nothing was pushed). Report the agents started for this task (one per stage, the verification included), and check for stray emulator, browser, stories-server and test processes; stop only the ones this task started.
6. Next task.

## Run note to give every task agent
"Create your worktree under the repo root's `.worktrees/` (the folder holding the bare repo, or the main work tree) with `git worktree add`. Move between folders only with the shell `cd` and absolute paths."
"The final verify runs only the fast parts (build, unit tests, screenshots, API calls, final checks); the slow E2E (emulator or device E2E, full browser E2E suites) is deferred to the epic's final verify at the end of the epic." Leave this note out only if the epic's run notes ask for per-task E2E.
"Close every agent you start: keep each stage agent's identity, reuse it only to continue the SAME stage, and never start a duplicate of a stage that is still running. If you are resumed after an interruption, stop any agent left over from before that you are not about to use, and re-run only the stage that did not report. Before your final report, list the agents you started and confirm none are left idle."

## Interruptions and pauses
- **Network error or a dead agent:** check the branch (`git log`, `git status`) and the agent list before acting. Resume the same agent by reusing its identity and say what to continue from. Never start a duplicate of work that may still be running.
- **The user pauses:** ask the running task to finish its current stage and commit to its task branch only, stop its processes and report exactly what is done and what remains. Leave the worktree. Save the resume steps and any unverified patch somewhere that survives a cleanup (a folder outside the scratchpad), write a short "Paused" section in the epic log, and note it in memory. On resume, remove the Paused section.
- **A hand-back that repeats or says "waiting":** it is usually the same report again or a stage still running. Confirm the state; do not re-ask or re-run.

## Open questions
Do not ask the user anything mid-epic; open items accumulate in the epic log's per-task sections. When the last task has merged:
1. Collect every unanswered item. Auto-resolved items are already ticked; do not ask them again unless the user unticked one. Ask them in rounds, **decisions first**, up to 4 questions per call, each with 2-4 concrete options and the recommendation first marked "(Recommended)". Give each question enough context to stand alone.
2. Write the answers into the epic log under "Owner answers" and tick the items.
3. An answer that changes code becomes one follow-up task (one branch for several small ones is fine); run it through the same loop.
4. If an answer is a request to change process or wording across the repo (for example a documentation pass), include it in the follow-up task.

## Finish
1. Dispatch a verifier on the epic branch to run the repo's full verification once (the heavy parts the per-task final verifies skipped: full E2E and the like). Tell the user it is running and roughly how long it should take.
2. If the verification is red, read the verdict as the repo's e2e docs describe (infra vs test). Rerun once, and only on infra. On test, or if the rerun fails, fix the cause as a follow-up task.
3. Report to the user in a few lines: the epic branch, what each task's reviews found and fixed, anything unverified or not run, and any unanswered questions. **Do not merge into the default branch.**

## Guarantees
- **Fully local.** Nothing is pushed, no PRs are opened, and a GitHub issue source is read-only. A task merges into the epic branch only when its checks pass and every review finding is fixed.
- **E2E only at the epic's final verify.** Each task's final verify runs only the fast checks; the slow E2E runs once, on the epic's final verify. The epic's run notes can ask for per-task E2E instead.
- **One task at a time for overlapping work.** Tasks that touch the same files run sequentially. Independent ones may run in parallel.
- **Cleanup.** After each task: worktree and branches removed, agents reported, only the task's own processes stopped.
- **The main agent never does task work.** Every task runs as a subagent and every stage the build flow names runs inside that task's dispatch; the independent check of a task's result is a dispatched verifier, never the orchestrator. If it catches itself about to do task work inline, it stops and dispatches instead.
- **Fix pass is dispatched, never inline.** Tasks run the build flow, whose fix passes (reviews and final-verify) are one implementer dispatch carrying the merged findings in a single brief, never inline work by the builder.
- **Never merge into the default branch.**
- **Worktrees under `.worktrees/`**, never elsewhere.
- **The epic log is the single record** of tasks, acceptance, open items and answers.