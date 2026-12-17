/**
 * factory-guard: block E2E/emulator shell commands for factory worker agents.
 *
 * Self-contained port of the slow-check guard policy (see core/factory/policy/slow-checks.json).
 * Allows factory/verifier (and non-factory sessions). Fails open on any error.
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

    function segments(cmd) {
      // heredoc bodies are data
      cmd = cmd.replace(/<<-?\s*['"]?(\w+)['"]?[^\n]*\n[\s\S]*?^\s*\1\s*$/gm, "HEREDOC");
      // quoted text is data, not commands
      cmd = cmd.replace(/'[^']*'|"(?:\\.|[^"\\])*"/g, "Q");
      const parts = cmd.split(/\|\||&&|[;|&\n()]/);
      const out = [];
      for (const part of parts) {
        let words = part.trim().split(/\s+/).filter(Boolean);
        while (words.length && (/^\w+=/.test(words[0]) || PREFIXES.has(words[0]) || /^-|^\d+[smh]?$/.test(words[0]))) {
          words.shift();
        }
        if (words.length) out.push(words.join(" "));
      }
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
