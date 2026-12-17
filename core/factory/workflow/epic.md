# Factory epic workflow

Harness-neutral spec for running a whole epic (a GitHub issue with sub-issues) as a series of factory builds on one epic branch. The harness provides the subagent/launch, question/ask and shell primitives; this spec describes the stages, the guarantees and the rules every epic run keeps.

**The role of the main agent is an orchestrator — never a worker.** Every task runs as a subagent that invokes the build flow, and every stage the build flow names runs inside that task's dispatch. The epic main agent never does task work itself — never implements, reviews, fixes, verifies, resolves or opens a PR. If it finds itself about to do task work inline, it stops and dispatches instead. Its own work is orchestration only: the epic branch, the plan files, the acceptance comment, the CI watch, the task merge, the epic PR, the issue close, the question rounds and the cleanup.

## Setup
1. Read the epic issue and every sub-issue, plus the repo's guidance files and CI workflows once. From them, write the **repo facts** block once (the format the build workflow's Preflight describes), including the commands and the environment workarounds the repo documents. Pass it to each task's brief as run notes so the build skips its own discovery. Do not hard-code them here.
2. Create the epic branch (`epic/<name>`) off the default branch and push it. If a worktree is needed for it, put it under the repo root's `.worktrees/` too. Open a **draft** epic PR into the default branch. Its body has Summary, Status, Sub-issues (a checklist) and Open questions.
3. For each sub-issue, write a plan file (from the plan template) in a scratchpad folder, filling in its "Seams and a test per requirement" table and its "Size" line. **Keep tasks small:** if a plan would change more than 5 production files (tests not counted), or both core logic and UI screens, split it into smaller tasks, each with its own plan and PR into the epic branch, and note the split in the epic PR's Sub-issues list. Order the tasks by dependency; tasks that touch the same files run one after another; independent ones may run in parallel.

## The task loop (one task at a time)
1. Start a task subagent (a general-purpose subagent) in the background with: "Run the factory build workflow on <plan>", the epic branch as the PR base, the rules above, and the run notes below. Keep a list of every agent you start.
2. When it reports, read the PR and its CI yourself; do not trust the report alone. If CI is red, send the agent back with the failing log; do not merge red.
3. When CI is green and every finding is fixed, post an **acceptance comment** on the task PR: CI result, each review's findings and fixes, what is unverified. Then squash-merge it into the epic branch.
4. Update the epic PR body: tick the sub-issue, add a `### From <task> (#PR)` section with the task's open items (auto-resolved ones ticked, with their answer and source), and note what is unverified. Close the sub-issue (a merge into a non-default branch does not close it).
5. **Clean up.** Remove the task's worktree and branches (local and remote). Report the agents started for this task (one per stage), and check for stray emulator, browser, stories-server and test processes; stop only the ones this task started.
6. Next task.

## Run note to give every task agent
"Create your worktree under the repo root's `.worktrees/` (the folder holding the bare repo, or the main work tree) with `git worktree add`. Move between folders only with the shell `cd` and absolute paths."
"Defer the slow verification (emulator or device E2E, full browser E2E suites) to the epic PR's CI: the final verify runs only the fast parts (build, unit tests, screenshots, API calls, final checks)." Leave this note out only if the epic's run notes ask for per-task E2E.
"Close every agent you start: keep each stage agent's identity, reuse it only to continue the SAME stage, and never start a duplicate of a stage that is still running. If you are resumed after an interruption, stop any agent left over from before that you are not about to use, and re-run only the stage that did not report. Before your final report, list the agents you started and confirm none are left idle."

## Interruptions and pauses
- **Network error or a dead agent:** check the branch (`git log`, `git status`), the PR and the agent list before acting. Resume the same agent by reusing its identity and say what to continue from. Never start a duplicate of work that may still be running.
- **The user pauses:** ask the running task to finish its current stage, commit and push to its task branch only, stop its processes and report exactly what is done and what remains. Leave the worktree. Save the resume steps and any unverified patch somewhere that survives a cleanup (a folder outside the scratchpad), write a short "Paused" section in the epic PR, and note it in memory. On resume, remove the Paused section.
- **A hand-back that repeats or says "waiting":** it is usually the same report again or a stage still running. Confirm the state; do not re-ask or re-run.

## Open questions
Do not ask the user anything mid-epic. Each task's open items live in the epic PR under its "From" section, and its own PR under `## Open items`. When the last task has merged:
1. Collect every unanswered item. Auto-resolved items are already ticked; do not ask them again unless the user unticked one. Ask them in rounds, **decisions first**, up to 4 questions per call, each with 2-4 concrete options and the recommendation first marked "(Recommended)". Give each question enough context to stand alone.
2. Write the answers into the epic PR under "Owner answers" and tick the items.
3. An answer that changes code becomes one follow-up task (one PR for several small ones is fine); run it through the same loop.
4. If an answer is a request to change process or wording across the repo (for example a documentation pass), include it in the follow-up task.

## Finish
1. Update the epic PR Status. Mark the epic PR **ready** (this starts the heavy CI, including any full emulator suite; tell the user it will run and roughly how long).
2. Watch the epic CI. If an emulator shard is red, read the job summary's infra or test verdict as the repo's e2e docs describe. Rerun the failed job once, and only on infra. On test, or if the rerun fails, fix the cause as a follow-up task.
3. Report to the user in a few lines: the epic PR link, what each task's reviews found and fixed, anything unverified or not run, and any unanswered questions. **Do not merge the epic PR.**

## Guarantees
- **E2E only at the epic PR's CI.** Each task's final verify runs only the fast checks; the slow E2E runs once on the epic PR's CI. The epic's run notes can ask for per-task E2E instead.
- **One task at a time for overlapping work.** Tasks that touch the same files run sequentially. Independent ones may run in parallel.
- **Cleanup.** After each task: worktree and branches removed, agents reported, only the task's own processes stopped.
- **The main agent never does task work.** Every task runs as a subagent and every stage the build flow names runs inside that task's dispatch; the epic main agent never implements, reviews, fixes, verifies, resolves or opens a PR itself. If it catches itself about to do task work inline, it stops and dispatches instead.
- **Fix pass is dispatched, never inline.** Tasks run the build flow, whose fix passes (reviews and final-verify) are one implementer dispatch carrying the merged findings in a single brief, never inline work by the builder.
- **Never merge the epic PR or the default branch.**
- **Worktrees under `.worktrees/`**, never elsewhere.
