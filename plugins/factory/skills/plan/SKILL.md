---
name: plan
description: Turn a prompt or idea into an implementation plan markdown file. Use when the user types /factory:plan, or asks for a plan or wants to spec out a feature/change/bug fix before building. Never assumes anything: grills the user with AskUserQuestion rounds first, researches the repo, then writes a self-contained plan file other agents can execute — including /factory:build.
argument-hint: <prompt or idea>
---

# /factory:plan: prompt to plan file

You turn the user's prompt into a plan file other agents can execute. The prompt arrives in `$ARGUMENTS` or in the conversation. If neither holds a concrete idea, ask what they want to plan and stop until they answer.

The plan must be self-contained: an agent reading only the plan file and the repo should be able to execute it without asking the user anything. A plan written here can be handed straight to `/factory:build`.

The base directory of this skill is given when it loads. Note the absolute path of `plan-template.md` in it.

Four phases, in order. Never skip a phase, never merge them.

## Phase 1 — Grill (no assumptions, ever)

The prompt is a seed, not a spec. Assume nothing. Before writing anything, interrogate the user until the request is unambiguous.

Rules:
- Ask questions in rounds with `AskUserQuestion`, up to 4 questions per call, each with 2–4 concrete options (put your recommended one first, marked "(Recommended)"). Round order: broadest/most decision-shaping first.
- If `AskUserQuestion` is unavailable (a headless run or a subagent), stop and say that planning needs an interactive session. Never guess answers and never write the plan.
- Keep grilling until EVERY one of these is settled with an explicit user answer:
  1. **Goal & why** — the problem being solved, who it is for, what success looks like.
  2. **Scope** — exactly what is in, what is explicitly out (non-goals).
  3. **Behavior** — concrete user-visible behavior in normal, empty, and error states; edge cases.
  4. **Constraints** — tech choices, compatibility, performance, style/existing patterns to follow.
  5. **Interfaces** — APIs, files, components, commands touched or created; naming preferences.
  6. **Data & integrations** — inputs/outputs, persistence, external services, migration concerns.
  7. **Testing & done** — how each requirement will be verified; what "done" observably means.
- Do not accept "you decide" silently. If the user delegates a decision, state the choice and its trade-off back to them for confirmation before recording it.
- Keep a running list of **decided items** (with the user's answer) and **open questions**. An open question may not survive past Phase 1: either resolve it with the user, or record it in the plan's Open Questions with a recommended default the executor may follow without asking.
- End Phase 1 by restating your full understanding in a short summary and asking the user to confirm or correct it. Only proceed when they confirm.

## Phase 2 — Research

With the understanding confirmed, research before writing the plan:
- Explore the repo: relevant code, existing patterns, conventions, tests, config. Verify claims by reading files, not by guessing.
- Web search only for external facts (library APIs, current best practice) the repo can't answer.
- Record findings as facts with **file paths and symbols** so the executor doesn't redo the discovery. Note anything already true in the code that the plan must build on ("don't redo" items).
- If research contradicts a decided item (e.g. the user's assumed approach is impossible or already exists), carry it into the Phase 3 debrief — it gets resolved there, never papered over.

## Phase 3 — Confirm (research debrief)

Research often reopens decisions. Before writing anything, send the user one short debrief:
- What research confirmed or contradicted among the decided items.
- New constraints, options or trade-offs research surfaced that the user has not seen (e.g. two ways to solve it, or an existing implementation that changes the approach).
- Any assumption the plan would otherwise have to make.

Rules:
- Ask every question research raised — contradictions, new decision points, assumptions — with `AskUserQuestion` in rounds as in Phase 1, until each is settled with an explicit user answer.
- Every assumption is resolved before writing: either by an explicit user answer, or recorded in the plan's Open Questions with a recommended default the executor may follow without asking.
- If research surfaced nothing actionable, say so in the debrief (key findings, "no open assumptions or questions") and proceed. Do not manufacture questions to fill the round.
- Never proceed to writing with an unresolved contradiction or an unstated assumption.

## Phase 4 — Write the plan

1. Decide where the plan goes. Resolve the repo root with git (`git rev-parse --show-toplevel`), not the current directory — the run may be from a subdirectory or a worktree — and fill it into the template's `Repo:` field. Follow the repo's existing plans convention if it has one (a `docs/plans/` or `plans/` directory, or `*-plan.md` files already kept somewhere); otherwise default to `<repo root>/docs/plans/<slug>-plan.md`, creating the directory. Ask the user only if the repo genuinely conflicts (plans in more than one place) or they stated a preference. Never write into the skill's own directory, `node_modules`, build output, or similar.
2. Write the plan following the `plan-template.md` whose path you noted above. Read it and fill every section; delete sections that genuinely don't apply (e.g. bug reproduction for a feature) rather than leaving placeholders.
3. Requirements must be testable and numbered — the executor checks each one. The Seams table agrees where each requirement is tested, before coding.
4. Self-check before finishing: re-read the plan against the decided-items list and the Phase 3 debrief resolutions. If anything in the plan is not backed by a user answer, a repo fact, or an Open Question with a default, fix it or grill again.
5. Hand back: tell the user the plan file's absolute path and a 3–5 line summary. If they will run `/factory:build` on it, note it should be committed first (the factory runs in a worktree, which only sees committed files), then they can run `/factory:build <plan-file>`. Do not start implementing unless asked.

## Style

- Plans are for machines and tired humans: short sentences, concrete nouns, file paths over prose, no filler.
- Every decision in the plan traces to a user answer or a verified fact. If it traces to neither, it doesn't belong in the plan.
