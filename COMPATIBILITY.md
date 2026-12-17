# Harness compatibility

The factory is a harness-neutral flow: the core (`core/factory/`) holds the shared report format, the plan template, the 8 stage bodies, the build/epic workflows and the guard policy, and each harness adapter (`adapters/opencode/`, and the Claude plugin at `plugins/factory/`) renders and enforces its own definitions. Everything the core specifies is identical across harnesses; everything harness-specific is in the adapter.

## OpenCode
- **Agent definition**: `adapters/opencode/agents/factory/*.md` — frontmatter `description`, `mode: subagent`, permissions deny `subagent` for all, deny `edit` for read-only stages (review-*, resolver, verifier, pr-opener). Body is the neutral core body.
- **Command/skill invocation**: slash commands (`/factory-build`, `/factory-epic`) under the installed config; the `factory-build` skill folder also carries the shared references.
- **Subagent launch/resume**: the `subagent` tool (background, `<background-result>`), `sessionID` reuse only for the same stage, like the global reference install.
- **Question/ask**: the `question` tool.
- **Shell backgrounding**: the shell tool's background option.
- **Hook/guard mechanism**: `plugins/factory-guard.js` — OpenCode plugin with `id: "factory-guard"` and `setup(ctx)`, denying E2E/emulator shell commands for factory worker agents except `factory/verifier`. Fails open on error; self-contained (embedded patterns, not read from the policy at runtime).
- **Model selection**: whatever the user has configured in the OpenCode config (no model pinning in the adapter).
- **Install location**: `~/.config/opencode/` — `agents/factory/*.md`, `commands/factory-*.md`, `skills/factory-build/` (SKILL.md + real report-format.md/plan-template.md, dereferenced from symlinks), `plugins/factory-guard.js`. Installed via `adapters/opencode/install.sh`.

## Claude
- **Agent definition**: `plugins/factory/agents/*.md` — Claude agent files with frontmatter (`description`, `tools:`, `model:`) and Claude-flavored bodies.
- **Command/skill invocation**: the `/factory:build` and `/factory:epic` built-in slash commands of the plugin.
- **Subagent launch/resume**: the Skill tool / built-in Agent tooling of the plugin (parallel reviewers, reused stage sessions).
- **Question/ask**: the built-in question-asking tool.
- **Shell backgrounding**: the Bash tool's background option.
- **Hook/guard mechanism**: a `PreToolUse` shell hook (`plugins/factory/hooks/guard_slow_checks.py`) denying E2E/emulator commands for `factory:<name>` agents except `factory:verifier`, driven from `hooks.json`. Fails open on any error. Note: this is how the Claude harness enforces the same policy that the OpenCode adapter enforces in JS.
- **Model selection**: the `model:` frontmatter on the agent files.
- **Install location**: the Claude plugin marketplace (`/plugin marketplace add marty-shields/ai-toolkit`, then `/plugin install factory@ai-toolkit`); the skill lives under `plugins/factory/skills/`.

## Other harnesses
Not verified. The core contract is harness-neutral by design, so a new adapter needs: the same 8 stage names, the same report format, the same policy, and a harness-native definition of each stage plus its launch, question, backgrounding and guard mechanics. `scripts/check-sync.sh` verifies the templates and policy match between any adapter and the core, and that an adapter is free of harness-specific references. Unverified paths of other harnesses are listed rather than invented.
