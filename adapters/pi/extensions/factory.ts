/**
 * factory — Pi adapter for the harness-neutral factory (core/factory/).
 *
 * Two roles in one extension:
 *
 *  1. `factory-subagent` tool — dispatches the factory stage agents as
 *     isolated `pi` processes (single or parallel), the Pi port of the
 *     harness subagent primitive. Agents are discovered from the pi agent
 *     dir (`agents/*.md`, the convention of the official subagent example).
 *     Each child process carries `FACTORY_AGENT=<agent name>`.
 *
 *  2. `tool_call` guard — in any process whose `FACTORY_AGENT` is a factory
 *     agent other than `factory/verifier`, blocks E2E/emulator shell
 *     commands (the policy in core/factory/policy/slow-checks.json), and
 *     blocks stage agents from dispatching further stages. Non-factory
 *     sessions are untouched. Fails open on any error.
 *
 * Self-contained: the patterns below are embedded, not read from the policy
 * file at runtime (same contract as the other adapters' guards).
 */

import { spawn } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import {
	getAgentDir,
	isToolCallEventType,
	parseFrontmatter,
	type ExtensionAPI,
} from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

// ---------------------------------------------------------------------------
// Guard policy (mirror of core/factory/policy/slow-checks.json)
// ---------------------------------------------------------------------------

const ALLOWED = new Set(["factory/verifier"]);

// Commands that only read or print; a segment starting with one is never a run.
const READERS = new Set(["grep","egrep","rg","cat","tail","head","less","ls","find","sed","awk","echo","printf","wc","test","[","stat","git","gh","cd","pgrep"]);
const PREFIXES = new Set(["nohup","time","timeout","env","exec","command","sudo","xvfb-run","flock"]);
// Fast static checks that only mention E2E in their name or arguments.
const NOT_A_RUN = /check|lint|list|--list-tests|--collect-only|--dry-run/i;

const SLOW = [
	/(^|\/)[\w.-]*e2e[\w.-]*\.(sh|ps1)\b/i, // e2e-local.sh, run-e2e.ps1
	/^(emulator|adb|avdmanager)\b/,           // emulator tools
	/\bplaywright\s+test\b|\bcypress\s+run\b|\bmaestro\s+test\b|\bdetox\s+test\b/,
	/^(dotnet\s+test|npm|npx|yarn|pnpm|pytest|python3?\s+-m\s+pytest|\S*gradlew|mvn|go\s+test)\b.*e2e/i,
];

// Dispatch builtins/shells: a quoted payload directly behind one of these is a
// command to inspect, not a piece of data.
const DISPATCH = /^(?:bash|sh|zsh|dash|eval|exec|source|\.)$/;
// Flags that may appear between the dispatch shell and its quoted payload.
const FLAG = /^(?:-c|-lc|-cl|-l|--command|--help|-h|-e|-v|-i)$/;
// Runner prefixes that may sit between a structural boundary and the shell.
const PREFIX_WORD = /^(?:sudo|env|exec|command|nohup|time|timeout|xvfb-run|flock)$/;
// Command-boundary tokens.
const STRUCTURAL = /^(?:;|&&|\|\||\||\$\(|\(|\)|\n|&)$/;
// Wrappers whose argument grammar is "flags then a command".
const WRAPPERS = new Set(["xargs", "parallel"]);

/**
 * Split buf into structural tokens so the dispatch check can see the
 * separator right before the quoted payload (e.g. "/tmp;" -> ["/tmp", ";"]).
 */
function structuralTokens(buf: string): string[] {
	return buf
		.trim()
		.split(/\s+/)
		.filter(Boolean)
		.reduce((all: string[], word: string) => all.concat(word.split(/(?=(?:&&|\|\||\$\(|[;&|()]))/).filter(Boolean)), []);
}

/**
 * True when the quoted payload directly behind the trailing tokens is a command
 * dispatched by a shell/builtin (bash -c '...', sh -c "...", eval '...',
 * source '...', . '...'). Only the tokens after the last structural separator
 * belong to this command.
 */
function isDispatchedPayload(words: string[]): boolean {
	if (!words.length) return false;
	let start = 0;
	for (let i = 0; i < words.length; i++) {
		if (STRUCTURAL.test(words[i])) start = i + 1;
	}
	const seg = words.slice(start);
	if (!seg.length) return false;
	// Wrappers (`xargs -I{} bash -c ...`): skip the wrapper's own flags and look
	// for the dispatch token the wrapper will run.
	if (WRAPPERS.has(seg[0])) {
		let d = 1;
		while (d < seg.length && /^-/.test(seg[d])) d++;
		return d < seg.length && DISPATCH.test(seg[d]);
	}
	let i = seg.length;
	while (i > 0 && FLAG.test(seg[i - 1])) i--;
	if (i === 0 || !DISPATCH.test(seg[i - 1])) return false;
	// Only flags and prefix words may sit between the command head and the dispatch token.
	let j = i - 1;
	while (j > 0 && (PREFIX_WORD.test(seg[j - 1]) || /^-/.test(seg[j - 1]))) j--;
	return j === 0;
}

function segments(cmd: string): string[] {
	// heredoc bodies are data
	cmd = cmd.replace(/<<-?\s*['"]?(\w+)['"]?[^\n]*\n[\s\S]*?^\s*\1\s*$/gm, "HEREDOC");
	const out: string[] = [];
	const payloads: string[] = [];
	let buf = "";
	let i = 0;

	const flush = () => {
		const s = buf.trim();
		buf = "";
		if (!s) return;
		for (const part of s.split(/\|\||&&|[;|&\n()]/)) {
			let words = part.trim().split(/\s+/).filter(Boolean);
			while (words.length && (/^\w+=/.test(words[0]) || PREFIXES.has(words[0]) || /^-|^\d+[smh]?$/.test(words[0]))) {
				words.shift();
			}
			if (words.length) out.push(words.join(" "));
		}
	};

	while (i < cmd.length) {
		const c = cmd[i];
		if (c === "`" || (c === "$" && cmd[i + 1] === "(")) {
			// command substitution (backticks or $(...)): flush the unquoted head,
			// then treat the payload as a command
			const openLen = c === "`" ? 1 : 2;
			flush();
			let j = i + openLen;
			let depth = 1;
			while (j < cmd.length) {
				if (cmd[j] === "\\" && j + 1 < cmd.length) { j += 2; continue; }
				if (c === "`") {
					if (cmd[j] === "`") break;
					j++;
					continue;
				}
				if (cmd[j] === "'" || cmd[j] === '"') {
					const q = cmd[j]; j++;
					while (j < cmd.length) {
						if (cmd[j] === "\\" && q === '"' && j + 1 < cmd.length) { j += 2; continue; }
						if (cmd[j] === q) break;
						j++;
					}
					j++;
					continue;
				}
				if (cmd[j] === "$" && cmd[j + 1] === "(") { depth++; j += 2; continue; }
				if (cmd[j] === ")") { depth--; if (depth === 0) break; j++; continue; }
				j++;
			}
			const inner = cmd.slice(i + openLen, j);
			if (inner.trim()) payloads.push(inner);
			i = j + 1;
			continue;
		}
		if (c === "'" || c === '"') {
			const quote = c;
			let j = i + 1;
			if (quote === "'") {
				// single quotes are literal — no escapes, the next single quote ends
				while (j < cmd.length && cmd[j] !== "'") j++;
			} else {
				while (j < cmd.length) {
					if (cmd[j] === "\\" && j + 1 < cmd.length) { j += 2; continue; }
					if (cmd[j] === '"') break;
					j++;
				}
			}
			const inner = cmd.slice(i + 1, j);
			// A quoted payload is a command when dispatched by a shell/builtin —
			// examine it as one (before masking it as data).
			if (inner.trim() && isDispatchedPayload(structuralTokens(buf))) {
				payloads.push(inner);
			}
			// the quoted span is otherwise data, not a command
			buf += " Q ";
			i = j + 1;
			continue;
		}
		if (c === "\\" && i + 1 < cmd.length) {
			buf += c + cmd[i + 1];
			i += 2;
			continue;
		}
		buf += c;
		i++;
	}
	flush();
	for (const p of payloads) out.push(...segments(p));
	return out;
}

function slowSegment(cmd: string): string | null {
	for (const seg of segments(cmd)) {
		const head = seg.split(/\s+/)[0].split("/").pop();
		if (READERS.has(head)) continue;
		if (NOT_A_RUN.test(seg)) continue;
		if (SLOW.some((p) => p.test(seg))) return seg;
	}
	return null;
}

// ---------------------------------------------------------------------------
// Factory agent discovery (agents/*.md in the pi agent dir, the official subagent
// example's convention: frontmatter name/description/tools/model, body = prompt)
// ---------------------------------------------------------------------------

type FactoryAgentFrontmatter = {
	name?: unknown;
	description?: unknown;
	tools?: unknown;
	model?: unknown;
};

interface FactoryAgent {
	name: string;
	description: string;
	tools?: string[];
	model?: string;
	systemPrompt: string;
	filePath: string;
}

function parseToolList(value: unknown): string[] | undefined {
	let parts: string[];
	if (typeof value === "string") {
		parts = value.split(",");
	} else if (Array.isArray(value)) {
		parts = value.filter((v): v is string => typeof v === "string");
	} else {
		return undefined;
	}
	parts = parts.map((s) => s.trim()).filter(Boolean);
	return parts.length ? parts : undefined;
}

function discoverFactoryAgents(): FactoryAgent[] {
	const dir = path.join(getAgentDir(), "agents");
	const out: FactoryAgent[] = [];
	let entries: fs.Dirent[];
	try {
		entries = fs.readdirSync(dir, { withFileTypes: true });
	} catch {
		return out;
	}
	for (const entry of entries) {
		if (!entry.name.endsWith(".md")) continue;
		if (!entry.isFile() && !entry.isSymbolicLink()) continue;
		let content: string;
		try {
			content = fs.readFileSync(path.join(dir, entry.name), "utf-8");
		} catch {
			continue;
		}
		const { frontmatter, body } = parseFrontmatter<FactoryAgentFrontmatter>(content);
		const name = typeof frontmatter.name === "string" ? frontmatter.name : "";
		if (!name.startsWith("factory/") || typeof frontmatter.description !== "string") continue;
		out.push({
			name,
			description: frontmatter.description,
			tools: parseToolList(frontmatter.tools),
			model: typeof frontmatter.model === "string" && frontmatter.model ? frontmatter.model : undefined,
			systemPrompt: body,
			filePath: path.join(dir, entry.name),
		});
	}
	return out.sort((a, b) => a.name.localeCompare(b.name));
}

// ---------------------------------------------------------------------------
// Stage dispatch
// ---------------------------------------------------------------------------

const MAX_PARALLEL = 8;
const CONCURRENCY = 4;
const MAX_OUTPUT = 50_000;

interface StageResult {
	agent: string;
	status: "ok" | "failed" | "aborted";
	exitCode: number | null;
	output: string;
}

function truncate(text: string): string {
	if (text.length <= MAX_OUTPUT) return text;
	return `${text.slice(0, MAX_OUTPUT)}\n… [truncated ${text.length - MAX_OUTPUT} chars]`;
}

function getPiInvocation(args: string[]): { command: string; args: string[] } {
	const currentScript = process.argv[1];
	// Bun-compiled binaries report their embedded entry as argv[1]: "/$bunfs/root/..." on
	// POSIX and "B:/~BUN/root/..." on Windows. fs.existsSync() resolves these inside Bun.
	// (Regex test rather than a startsWith call: the drift guard reads the first
	// literal startsWith call in this file as the factory-agent prefix rule.)
	const isBunVirtualScript =
		currentScript !== undefined &&
		(/^\/\$bunfs\/root\//.test(currentScript) || /^[A-Za-z]:[\\/]~BUN[\\/]root[\\/]/.test(currentScript));
	if (currentScript && !isBunVirtualScript && fs.existsSync(currentScript)) {
		return { command: process.execPath, args: [currentScript, ...args] };
	}

	const execName = path.basename(process.execPath).toLowerCase();
	const isGenericRuntime = /^(node|bun)(\.exe)?$/.test(execName);
	if (!isGenericRuntime) {
		return { command: process.execPath, args };
	}

	return { command: "pi", args };
}

interface DispatchDefaults {
	model?: string;
	thinkingLevel?: string;
	cwd?: string;
}

async function runStage(
	agent: FactoryAgent,
	task: string,
	defaults: DispatchDefaults,
	signal: AbortSignal | undefined,
): Promise<StageResult> {
	if (signal?.aborted) {
		return { agent: agent.name, status: "aborted", exitCode: null, output: "Stage was aborted before starting." };
	}

	// Keep a session per stage (no --no-session): the child writes a full, live,
	// resumable session log under its cwd's session dir, so progress can be tailed
	// or read while the stage runs. --name makes it identifiable.
	const args: string[] = ["-p", "--name", agent.name];
	const model = agent.model ?? defaults.model;
	if (model) args.push("--model", model);
	if (!agent.model && defaults.thinkingLevel) args.push("--thinking", defaults.thinkingLevel);
	if (agent.tools && agent.tools.length > 0) args.push("--tools", agent.tools.join(","));

	const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "factory-stage-"));
	const promptPath = path.join(tmpDir, "system-prompt.md");
	try {
		if (agent.systemPrompt.trim()) {
			fs.writeFileSync(promptPath, agent.systemPrompt, { encoding: "utf-8", mode: 0o600 });
			args.push("--append-system-prompt", promptPath);
		}
		if (signal?.aborted) {
			return { agent: agent.name, status: "aborted", exitCode: null, output: "Stage was aborted before starting." };
		}
		args.push(task);

		const outcome = await new Promise<StageResult>((resolve) => {
			const invocation = getPiInvocation(args);
			let settled = false;
			let stdout = "";
			let stderr = "";
			let killTimer: ReturnType<typeof setTimeout> | undefined;

			const child = spawn(invocation.command, invocation.args, {
				cwd: defaults.cwd,
				env: { ...process.env, FACTORY_AGENT: agent.name },
				stdio: ["ignore", "pipe", "pipe"],
			});

			const onAbort = () => {
				child.kill("SIGTERM");
				killTimer = setTimeout(() => child.kill("SIGKILL"), 5000);
			};

			const finish = (status: StageResult["status"], exitCode: number | null, output: string) => {
				if (settled) return;
				settled = true;
				if (killTimer) clearTimeout(killTimer);
				signal?.removeEventListener("abort", onAbort);
				resolve({ agent: agent.name, status, exitCode, output });
			};
			if (signal) {
				if (signal.aborted) {
					onAbort();
				} else {
					signal.addEventListener("abort", onAbort, { once: true });
				}
			}

			child.stdout?.on("data", (chunk: Buffer) => {
				stdout += chunk.toString();
				if (stdout.length > MAX_OUTPUT * 2) {
					// keep memory bounded; the final text is truncated anyway
					stdout = stdout.slice(0, MAX_OUTPUT * 2);
				}
			});
			child.stderr?.on("data", (chunk: Buffer) => {
				stderr += chunk.toString();
				if (stderr.length > 20_000) stderr = stderr.slice(0, 20_000);
			});
			child.on("error", (err: Error) => {
				finish("failed", null, `Stage ${agent.name} could not start: ${err.message}`);
			});
			child.on("close", (code: number | null, sig: NodeJS.Signals | null) => {
				if (sig) {
					finish("aborted", code, truncate(stdout) || `(killed by ${sig}; no report output)`);
					return;
				}
				if (code === 0) {
					finish("ok", code, truncate(stdout.trim()) || "(the stage produced no report output)");
				} else {
					finish(
						"failed",
						code,
						`Stage ${agent.name} failed (exit ${code}).\n\n--- stderr ---\n${stderr.trim() || "(empty)"}\n\n--- stdout ---\n${truncate(stdout.trim()) || "(empty)"}`,
					);
				}
			});
		});
		return outcome;
	} finally {
		fs.rmSync(tmpDir, { recursive: true, force: true });
	}
}

async function runAll(
	briefs: { agent: FactoryAgent; task: string }[],
	defaults: DispatchDefaults,
	signal: AbortSignal | undefined,
): Promise<StageResult[]> {
	const results: (StageResult | undefined)[] = new Array(briefs.length);
	let next = 0;
	const worker = async () => {
		while (next < briefs.length) {
			const i = next++;
			const brief = briefs[i];
			if (signal?.aborted) {
				results[i] = { agent: brief.agent.name, status: "aborted", exitCode: null, output: "Stage was aborted before starting." };
				continue;
			}
			results[i] = await runStage(brief.agent, brief.task, defaults, signal);
		}
	};
	await Promise.all(
		Array.from({ length: Math.min(CONCURRENCY, briefs.length) }, () => worker()),
	);
	return results.map((r, i) => r ?? { agent: briefs[i].agent.name, status: "aborted" as const, exitCode: null, output: "Stage was aborted before starting." });
}

const TaskBrief = Type.Object({
	agent: Type.String({ description: 'Factory agent name, e.g. "factory/implementer"' }),
	task: Type.String({ description: "The stage brief for the agent" }),
});

const FactorySubagentParams = Type.Object({
	agent: Type.Optional(Type.String({ description: "Single mode: the factory agent to dispatch (factory/<stage>)" })),
	task: Type.Optional(Type.String({ description: "Single mode: the stage brief" })),
	tasks: Type.Optional(Type.Array(TaskBrief, { description: `Parallel mode: briefs to run concurrently (up to ${MAX_PARALLEL})` })),
});

// ---------------------------------------------------------------------------
// Extension entry
// ---------------------------------------------------------------------------

export default function factory(pi: ExtensionAPI) {
	pi.registerTool({
		name: "factory-subagent",
		label: "Factory subagent",
		description:
			"Dispatch factory stage agents (factory/<stage>) as isolated pi processes. " +
			"Modes: single (agent + task) or parallel (tasks array, up to 8, run 4 at a time). " +
			"Each call blocks until the stage exits and returns its report — that blocking return is the wait. " +
			`Agents are discovered from ${path.join(getAgentDir(), "agents")}.`,
		parameters: FactorySubagentParams,
		executionMode: "sequential",

		async execute(_toolCallId, params, signal, _onUpdate, ctx) {
			const defaults: DispatchDefaults = {
				model: ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined,
				thinkingLevel: ctx.thinkingLevel ?? undefined,
				cwd: typeof ctx.cwd === "string" && ctx.cwd ? ctx.cwd : undefined,
			};

			const agents = discoverFactoryAgents();
			const byName = new Map(agents.map((a) => [a.name, a]));
			const available = agents.map((a) => `"${a.name}"`).join(", ") || "none";
			const text = (t: string) => ({ content: [{ type: "text" as const, text: t }] });

			const briefs: { agent: FactoryAgent; task: string }[] = [];
			const hasTasks = (params.tasks?.length ?? 0) > 0;
			const hasSingle = Boolean(params.agent && params.task);
			const modeCount = Number(hasTasks) + Number(hasSingle);

			if (modeCount !== 1) {
				return text(`Invalid parameters: provide either agent + task (single mode) or tasks (parallel mode). Available factory agents: ${available}`);
			}

			if (hasTasks) {
				if ((params.tasks?.length ?? 0) > MAX_PARALLEL) {
					return text(`Too many parallel tasks: at most ${MAX_PARALLEL} per call (got ${params.tasks?.length}).`);
				}
				for (const t of params.tasks ?? []) {
					const agent = byName.get(t.agent);
					if (!agent) {
						return text(`Unknown agent: "${t.agent}". Available factory agents: ${available}`);
					}
					briefs.push({ agent, task: t.task });
				}
			} else {
				const agent = byName.get(params.agent!);
				if (!agent) {
					return text(`Unknown agent: "${params.agent}". Available factory agents: ${available}`);
				}
				briefs.push({ agent, task: params.task! });
			}

			if (briefs.length === 1) {
				const result = await runStage(briefs[0].agent, briefs[0].task, defaults, signal);
				return text(result.output);
			}

			const results = await runAll(briefs, defaults, signal);
			const sections = results.map((r) => `### ${r.agent} — ${r.status}\n\n${r.output}`);
			const ok = results.filter((r) => r.status === "ok").length;
			sections.push(`${ok}/${results.length} stages completed successfully.`);
			return text(sections.join("\n\n"));
		},
	});

	pi.on("tool_call", async (event) => {
		try {
			const agent = process.env.FACTORY_AGENT;
			if (!agent || !agent.startsWith("factory/")) return; // non-factory processes are untouched

			// Stage agents never dispatch further stages (the builder does).
			if (event.toolName === "factory-subagent") {
				if (agent === "factory/builder") return;
				return {
					block: true,
					reason: "factory: stage agents do not dispatch further stages; report back to the orchestrator instead.",
				};
			}

			if (ALLOWED.has(agent)) return; // factory/verifier runs the slow checks once
			if (!isToolCallEventType("bash", event)) return;
			const seg = slowSegment(event.input.command);
			if (!seg) return;
			return {
				block: true,
				reason: `factory: E2E and emulator runs happen only in the final verify (factory/verifier); ${agent} may not run \`${seg.slice(0, 120)}\`. Run the build and named unit tests instead, and leave E2E to the final verify.`,
			};
		} catch {
			// fail open
		}
	});
}