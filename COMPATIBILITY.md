# Harness compatibility

The factory is a harness-neutral flow: the core (`core/factory/`) holds the shared report format, the plan template, the 8 stage bodies, the build/epic workflows and the guard policy, and each harness adapter (`adapters/opencode/`, `adapters/pi/`, and the Claude plugin at `plugins/factory/`) renders and enforces its own definitions. Everything the core specifies is identical across harnesses; everything harness-specific is in the adapter.

The `plan` skill (grill the user → research → confirm the findings in a debrief round → write a self-contained plan file) is not part of the factory and lives in all three harnesses: `adapters/opencode/skills/plan/`, `adapters/pi/skills/plan/`, and the plugin's `skills/plan/` (`/factory:plan`). Its template is the single shared `core/plan/plan-template.md` — symlinked by both adapters and a byte-identical real copy in the plugin, which `scripts/check-sync.sh` enforces. Only the question mechanics in each `SKILL.md` are harness-specific: OpenCode has a question tool, Claude has `AskUserQuestion`, Pi asks directly in the conversation; all three variants stop in headless runs instead of guessing.

## OpenCode
- **Agent definition**: `adapters/opencode/agents/factory/*.md` — frontmatter `description`, `mode: subagent`, permissions deny `subagent` for all, deny `edit` for read-only stages (review-*, resolver, verifier, pr-opener). Body is the neutral core body.
- **Command/skill invocation**: slash commands (`/factory-build`, `/factory-epic`) under the installed config; the `factory-build` skill folder also carries the shared references.
- **Subagent launch/resume**: the `subagent` tool (background, `<background-result>`), `sessionID` reuse only for the same stage, like the global reference install.
- **Question/ask**: the `question` tool.
- **Shell backgrounding**: the shell tool's background option.
- **Hook/guard mechanism**: `plugins/factory-guard.js` — OpenCode plugin with `id: "factory-guard"` and `setup(ctx)`, denying E2E/emulator shell commands for factory worker agents except `factory/verifier`. Fails open on error; self-contained (embedded patterns, not read from the policy at runtime).
- **Model selection**: whatever the user has configured in the OpenCode config (no model pinning in the adapter).
- **Install location**: `~/.config/opencode/` — `agents/factory/*.md`, `commands/factory-*.md`, `skills/factory-build/` (SKILL.md + real report-format.md/plan-template.md, dereferenced from symlinks), `skills/plan/` (the standalone plan skill: SKILL.md + plan-template.md dereferenced from the `core/plan/` symlink), `plugins/factory-guard.js`. Installed via `adapters/opencode/install.sh`, which installs every skill directory under `adapters/opencode/skills/`.

## Claude
- **Agent definition**: `plugins/factory/agents/*.md` — Claude agent files with frontmatter (`description`, `tools:`, `model:`) and Claude-flavored bodies.
- **Command/skill invocation**: the `/factory:build`, `/factory:epic` and `/factory:plan` built-in slash commands of the plugin.
- **Subagent launch/resume**: the Skill tool / built-in Agent tooling of the plugin (parallel reviewers, reused stage sessions).
- **Question/ask**: the built-in question-asking tool.
- **Shell backgrounding**: the Bash tool's background option.
- **Hook/guard mechanism**: a `PreToolUse` shell hook (`plugins/factory/hooks/guard_slow_checks.py`) denying E2E/emulator commands for `factory:<name>` agents except `factory:verifier`, driven from `hooks.json`. Fails open on any error. Note: this is how the Claude harness enforces the same policy that the OpenCode adapter enforces in JS.
- **Model selection**: the `model:` frontmatter on the agent files.
- **Install location**: the Claude plugin marketplace (`/plugin marketplace add marty-shields/ai-toolkit`, then `/plugin install factory@ai-toolkit`); the skill lives under `plugins/factory/skills/`.

## Pi
- **Agent definition**: `adapters/pi/agents/factory-*.md` — Pi agent files with frontmatter `name: factory/<stage>`, `description`, `tools`; the body is the neutral core body. Pi has no native subagent registry, so the adapter's extension discovers them from the agent dir's `agents/` (the convention of the official `subagent` example). Read-only stages (review-*, resolver, verifier, pr-opener) get `read, bash, grep, find, ls`; the implementer also gets `edit, write`. A ninth agent, `factory/builder`, carries the build-flow orchestration for the epic flow (Pi has no general-purpose subagent to dispatch).
- **Command/skill invocation**: prompt templates (`/factory-build`, `/factory-epic`) under the installed prompts dir; the `factory-build` skill folder also carries the shared references; the `epic` skill (`/skill:epic`) is the skill-form twin of the `/factory-epic` prompt — same flow, same `factory/builder` dispatches, its own copy of the factory plan template.
- **Subagent launch/resume**: the `factory-subagent` tool registered by `extensions/factory.ts` — each stage runs as an isolated `pi` process keeping a full session (`--name <stage>`, system prompt via `--append-system-prompt`), single or parallel (up to 8, 4 concurrent); the call blocks until the stage exits and returns its report. The stage session is recorded live under the child's cwd session dir, so progress can be tailed or read while the stage runs, and an interrupted stage's session can be resumed with `pi --resume`. The tool still returns no session id: to continue a stage after a clean exit, dispatch it again with its previous report. Children carry `FACTORY_AGENT=<name>`; stage agents may not dispatch further stages (the extension blocks `factory-subagent` calls from them, mirroring the OpenCode `subagent` deny).
- **Question/ask**: the orchestrator asks the user directly in the conversation (Pi has no question tool); headless runs leave items unchecked and say so.
- **Shell backgrounding**: none needed — the dispatch call is the blocking wait; long shell commands follow report-format's single-blocking-wait rule.
- **Guard mechanism**: the same extension's `tool_call` handler — in a process whose `FACTORY_AGENT` is a factory agent other than `factory/verifier`, it blocks E2E/emulator bash commands (and stage-agent stage dispatch), mirroring the OpenCode plugin. Fails open on error; self-contained (embedded patterns, not read from the policy at runtime).
- **Model selection**: inherits the dispatching session's model and thinking level unless the agent file pins one (none do).
- **Install location**: `~/.pi/agent/` (or `PI_CODING_AGENT_DIR`) — `agents/factory-*.md`, `prompts/factory-*.md`, `skills/factory-build/` (SKILL.md + real report-format.md/plan-template.md, dereferenced from symlinks), `skills/plan/` (the standalone plan skill: SKILL.md + plan-template.md dereferenced from the `core/plan/` symlink), `skills/epic/` (the epic skill: SKILL.md + plan-template.md dereferenced from the `core/factory/` symlink), `extensions/factory.ts`. Installed via `adapters/pi/install.sh`, which installs every skill directory under `adapters/pi/skills/`.

## Other harnesses
Not verified. The core contract is harness-neutral by design, so a new adapter needs: the same 8 stage names, the same report format, the same policy, and a harness-native definition of each stage plus its launch, question, backgrounding and guard mechanics. `scripts/check-sync.sh` verifies the templates and policy match between any adapter and the core, and that an adapter is free of harness-specific references. Unverified paths of other harnesses are listed rather than invented.
