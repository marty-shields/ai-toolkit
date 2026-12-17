/**
 * factory-guard: block E2E/emulator shell commands for factory worker agents.
 *
 * Self-contained port of the slow-check guard policy (see core/factory/policy/slow-checks.json).
 * Allows factory/verifier (and non-factory sessions). Fails open on any error.
 *
 * Scope (a heuristic, not a shell parser):
 *  - segments are split on shell separators; a segment is never a run if it starts
 *    with a reader/print command, or mentions a static check/list/dry-run marker
 *  - quoted text is data, UNLESS it is dispatched: `bash -c '...'`, `sh -c "..."`,
 *    `eval '...'`, `source '...'`, `. '...'`, `xargs -I{} bash -c '...'` (wrapper flags skipped)
 *  - command substitution (backticks and $(...)) payloads are inspected as commands
 *  - a quoted payload is only treated as a command when the dispatch token sits at
 *    the head or directly after a command separator; `grep 'bash -c ...' file` is
 *    data, not dispatch
 *  - not handled (would need a real shell parser): `find -exec ... {}` and other
 *    deeply-flagged wrappers, variable/arithmetic expansions. Fails open.
 */
export default {
  id: "factory-guard",
  async setup(ctx) {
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
    // Command-boundary tokens (and the masked-placeholder pseudo-token is excluded
    // on purpose: a quote after an earlier quoted argument is not a dispatch).
    const STRUCTURAL = /^(?:;|&&|\|\||\||\$\(|\(|\)|\n|&)$/;
    // Wrappers whose argument grammar is "flags then a command". Anything else
    // before the dispatch token (e.g. `grep bash -c 'x'`) is data, not dispatch.
    const WRAPPERS = new Set(["xargs", "parallel"]);

    // Split buf into structural tokens so the dispatch check can see the
    // separator right before the quoted payload (e.g. "/tmp;" -> ["/tmp", ";"]).
    function structuralTokens(buf) {
      return buf
        .trim()
        .split(/\s+/)
        .filter(Boolean)
        .reduce((all, word) => all.concat(word.split(/(?=(?:&&|\|\||\$\(|[;&|()]))/).filter(Boolean)), []);
    }

    // True when the quoted payload directly behind the trailing tokens is a command
    // dispatched by a shell/builtin (bash -c '...', sh -c "...", eval '...', source '...', . '...').
    // Only the tokens after the last structural separator belong to this command.
    function isDispatchedPayload(words) {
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

    function segments(cmd) {
      // heredoc bodies are data
      cmd = cmd.replace(/<<-?\s*['"]?(\w+)['"]?[^\n]*\n[\s\S]*?^\s*\1\s*$/gm, "HEREDOC");
      const out = [];
      const payloads = [];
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

    function slowSegment(cmd) {
      for (const seg of segments(cmd)) {
        const head = seg.split(/\s+/)[0].split("/").pop();
        if (READERS.has(head)) continue;
        if (NOT_A_RUN.test(seg)) continue;
        if (SLOW.some((p) => p.test(seg))) return seg;
      }
      return null;
    }

    const factoryAgent = (event) => {
      const a = event && (event.agent || event.agentID || event.agent_id || (event.source && event.source.agent));
      return typeof a === "string" && a.startsWith("factory/") ? a : null;
    };

    await ctx.permission.hook("evaluate", async (event) => {
      try {
        const agent = factoryAgent(event);
        if (!agent || ALLOWED.has(agent)) return;
        if (event.action !== "shell" && event.action !== "bash") return;
        const resources = Array.isArray(event.resources) ? event.resources : [];
        const cmd = resources.map((r) => (typeof r === "string" ? r : JSON.stringify(r))).join(" ");
        if (!cmd) return;
        const seg = slowSegment(cmd);
        if (!seg) return;
        event.effect = "deny";
        event.message = `factory: E2E and emulator runs happen only in the final verify (factory/verifier); ${agent} may not run \`${seg.slice(0, 120)}\`. Run the build and named unit tests instead, and leave E2E to the final verify.`;
      } catch (_) {
        // fail open
      }
    });
  },
};
