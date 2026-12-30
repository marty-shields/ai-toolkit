#!/usr/bin/env bash
# check-sync.sh — drift guard for the harness-neutral factory.
#
# Fails (exit 1, with a clear message for every failed check) when:
#   1. core/factory/report-format.md differs from plugins/factory/skills/build/report-format.md
#   2. core/factory/plan-template.md differs from plugins/factory/skills/build/plan-template.md
#   2b. core/plan/plan-template.md differs from plugins/factory/skills/plan/plan-template.md
#   3. an adapter (adapters/opencode/ or adapters/pi/) is missing any of the 8 stage
#      agents or its report-format.md, and each adapter agent's body (after its YAML
#      frontmatter) is byte-identical to core/factory/agents/<name>.body.md
#   4. the guard patterns in plugins/factory/hooks/guard_slow_checks.py,
#      adapters/opencode/plugins/factory-guard.js or adapters/pi/extensions/factory.ts
#      disagree with core/factory/policy/slow-checks.json
#   5. any file under adapters/opencode/ or adapters/pi/ carries a harness-specific
#      reference (the Pi adapter additionally bans OpenCode/plugin references; and the
#      build/epic commands must mention .worktrees/ and never .claude/worktrees/;
#      the Pi epic skill must exist and mention .worktrees/)
#      — note: the two byte-identical templates (skills/factory-build/report-format.md and
#      plan-template.md) are excluded from the tool-name bans, because they must stay
#      byte-identical to the Claude plugin copies, which carry Claude phrasing in that one section
#   6. the OpenCode plugin does not default-export an object with a non-empty stable id and a setup(),
#      or the Pi extension does not default-export a function that registers the
#      factory-subagent tool and carries the tool_call guard handler
#   7. tools/usage-report.py is not marked Claude-only (docstring + README Tools section)
#
# Usage: bash scripts/check-sync.sh [REPO_ROOT]
set -uo pipefail
ROOT="${1:-$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)}"
python3 - "$ROOT" <<'PY'
import ast
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(sys.argv[1]).resolve()
failures = []


def fail(msg):
    failures.append(msg)


def read_text(rel):
    return (ROOT / rel).read_text(encoding="utf-8", errors="strict")


# --- checks 1 & 2: templates byte-identical
for name in ("report-format.md", "plan-template.md"):
    core = ROOT / "core/factory" / name
    claude = ROOT / "plugins/factory/skills/build" / name
    if not core.exists():
        fail(f"core/factory/{name} is missing")
        continue
    if not claude.exists():
        fail(f"plugins/factory/skills/build/{name} is missing")
        continue
    try:
        if core.read_bytes() != claude.read_bytes():
            fail(f"core/factory/{name} differs from plugins/factory/skills/build/{name} (must be byte-identical)")
    except OSError as e:
        fail(f"cannot read the {name} pair: {e}")

# --- check 2b: the plan skill's template is shared between core and the Claude plugin
core_plan = ROOT / "core/plan/plan-template.md"
claude_plan = ROOT / "plugins/factory/skills/plan/plan-template.md"
if not core_plan.exists():
    fail("core/plan/plan-template.md is missing")
elif not claude_plan.exists():
    fail("plugins/factory/skills/plan/plan-template.md is missing")
else:
    try:
        if core_plan.read_bytes() != claude_plan.read_bytes():
            fail("core/plan/plan-template.md differs from plugins/factory/skills/plan/plan-template.md (must be byte-identical)")
    except OSError as e:
        fail(f"cannot read the plan skill template pair: {e}")

# --- check 3: adapter completeness + body parity
AGENTS = ["implementer", "verifier", "review-quality", "review-tests",
          "review-requirements", "review-security", "resolver", "pr-opener"]
for a in AGENTS:
    f = ROOT / "adapters/opencode/agents/factory" / f"{a}.md"
    if not f.exists():
        fail(f"adapters/opencode/agents/factory/{a}.md is missing")
report_format = ROOT / "adapters/opencode/skills/factory-build/report-format.md"
if not report_format.exists():
    fail("adapters/opencode/skills/factory-build/report-format.md is missing")
elif not report_format.read_text(encoding="utf-8").strip():
    fail("adapters/opencode/skills/factory-build/report-format.md is empty")

for a in AGENTS:
    f = ROOT / "adapters/pi/agents" / f"factory-{a}.md"
    if not f.exists():
        fail(f"adapters/pi/agents/factory-{a}.md is missing")
if not (ROOT / "adapters/pi/agents" / "factory-builder.md").exists():
    fail("adapters/pi/agents/factory-builder.md is missing")
pi_report_format = ROOT / "adapters/pi/skills/factory-build/report-format.md"
if not pi_report_format.exists():
    fail("adapters/pi/skills/factory-build/report-format.md is missing")
elif not pi_report_format.read_text(encoding="utf-8").strip():
    fail("adapters/pi/skills/factory-build/report-format.md is empty")

# --- check 3b: adapter agent bodies must match the neutral core bodies byte-for-byte
for a in AGENTS:
    adapter = ROOT / "adapters/opencode/agents/factory" / f"{a}.md"
    core = ROOT / "core/factory/agents" / f"{a}.body.md"
    if not adapter.exists() or not core.exists():
        continue  # existence problems are already reported above
    text = adapter.read_text(encoding="utf-8", errors="strict")
    m = re.match(r"^---\s*\n(.*?)\n---\s*\n", text, re.S)
    if not m:
        fail(f"adapters/opencode/agents/factory/{a}.md has no YAML frontmatter")
        continue
    body = text[m.end():]
    if body != core.read_text(encoding="utf-8", errors="strict"):
        fail(f"adapters/opencode/agents/factory/{a}.md body differs from core/factory/agents/{a}.body.md")

# --- check 3b (Pi): same body parity for the Pi adapter's stage agents
for a in AGENTS:
    adapter = ROOT / "adapters/pi/agents" / f"factory-{a}.md"
    core = ROOT / "core/factory/agents" / f"{a}.body.md"
    if not adapter.exists() or not core.exists():
        continue  # existence problems are already reported above
    text = adapter.read_text(encoding="utf-8", errors="strict")
    m = re.match(r"^---\s*\n(.*?)\n---\s*\n", text, re.S)
    if not m:
        fail(f"adapters/pi/agents/factory-{a}.md has no YAML frontmatter")
        continue
    body = text[m.end():]
    if body != core.read_text(encoding="utf-8", errors="strict"):
        fail(f"adapters/pi/agents/factory-{a}.md body differs from core/factory/agents/{a}.body.md")

# --- check 4: guard pattern parity (fail safe)
policy_path = ROOT / "core/factory/policy/slow-checks.json"
try:
    policy = json.loads(policy_path.read_text(encoding="utf-8"))
except Exception as e:
    fail(f"cannot read core/factory/policy/slow-checks.json: {e}")
    policy = None


def extract_python_hook():
    src_path = ROOT / "plugins/factory/hooks/guard_slow_checks.py"
    try:
        tree = ast.parse(src_path.read_text(encoding="utf-8"))
    except Exception as e:
        return None, f"cannot parse plugins/factory/hooks/guard_slow_checks.py: {e}"
    readers = prefixes = allowed = None
    not_a_run = None  # (pattern, flags)
    slow = None  # list of (pattern, flags)
    prefix = None

    def call_flags(flags_node):
        if flags_node is None:
            return ""
        if isinstance(flags_node, ast.Attribute):
            mapping = {"I": "i", "i": "i", "M": "m", "S": "s", "A": "a", "X": "x"}
            if flags_node.attr in mapping:
                return mapping[flags_node.attr]
        return None

    def regex_call(node):
        if not (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                and node.func.attr == "compile"
                and isinstance(node.func.value, ast.Name)
                and node.func.value.id == "re"):
            return None
        if len(node.args) < 1 or not isinstance(node.args[0], ast.Constant) or not isinstance(node.args[0].value, str):
            return None
        flags = call_flags(node.args[1] if len(node.args) > 1 else None)
        if flags is None:
            return None
        return (node.args[0].value, flags)

    for node in tree.body:
        if isinstance(node, ast.Assign) and isinstance(node.targets[0], ast.Name):
            name = node.targets[0].id
            if name == "ALLOWED":
                try:
                    allowed = set(ast.literal_eval(node.value))
                except Exception:
                    return None, "cannot parse ALLOWED in the guard hook"
            elif name == "READERS":
                try:
                    readers = set(ast.literal_eval(node.value))
                except Exception:
                    return None, "cannot parse READERS in the guard hook"
            elif name == "PREFIXES":
                try:
                    prefixes = set(ast.literal_eval(node.value))
                except Exception:
                    return None, "cannot parse PREFIXES in the guard hook"
            elif name == "NOT_A_RUN":
                not_a_run = regex_call(node.value)
                if not_a_run is None:
                    return None, "cannot parse NOT_A_RUN in the guard hook"
            elif name == "SLOW":
                if not isinstance(node.value, ast.List):
                    return None, "cannot parse SLOW in the guard hook"
                slow = []
                for el in node.value.elts:
                    r = regex_call(el)
                    if r is None:
                        return None, "cannot parse a SLOW entry in the guard hook"
                    slow.append(r)

    if readers is None or prefixes is None or allowed is None or not_a_run is None or slow is None:
        return None, "guard hook is missing a required constant"

    for node in ast.walk(tree):
        if (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                and node.func.attr == "startswith" and len(node.args) == 1
                and isinstance(node.args[0], ast.Constant)
                and isinstance(node.args[0].value, str)
                and node.args[0].value.startswith("factory")):
            prefix = node.args[0].value
            break
    if prefix is None:
        return None, "cannot find the factory-agent prefix rule in the guard hook"

    return {"readers": readers, "prefixes": prefixes,
            "not_a_run": not_a_run, "slow": slow,
            "allowed_roles": set(s.split(":")[-1].split("/")[-1] for s in allowed),
            "prefix": prefix}, None


def extract_js_like_plugin(rel):
    src_path = ROOT / rel
    try:
        src = src_path.read_text(encoding="utf-8")
    except OSError as e:
        return None, f"cannot read {rel}: {e}"

    def find_str_set(name):
        m = re.search(r"const\s+" + name + r"\s*=\s*new Set\(\[(.*?)\]\)", src, re.S)
        if not m:
            return None
        strings = re.findall(r"[\"']((?:[^\"']|\\.)*)[\"']", m.group(1))
        return set(strings)

    readers = find_str_set("READERS")
    prefixes = find_str_set("PREFIXES")
    allowed = find_str_set("ALLOWED")
    if readers is None or prefixes is None or allowed is None:
        return None, "cannot find the READERS/PREFIXES/ALLOWED sets in the plugin"

    def regex_literals(fragment):
        out = []
        for m in re.finditer(r"/((?:\\.|[^/\\])+)/([a-z]*)", fragment):
            body = m.group(1).replace("\\/", "/")
            out.append((body, m.group(2)))
        return out

    m = re.search(r"const\s+NOT_A_RUN\s*=\s*/((?:\\.|[^/\\])+)/([a-z]*)", src)
    if not m:
        return None, "cannot find the NOT_A_RUN pattern in the plugin"
    not_a_run = (m.group(1).replace("\\/", "/"), m.group(2))

    m = re.search(r"const\s+SLOW\s*=\s*\[(.*?)\]\s*;", src, re.S)
    if not m:
        return None, "cannot find the SLOW patterns in the plugin"
    slow_block = re.sub(r"//[^\n]*", "", m.group(1))
    slow = regex_literals(slow_block)
    if not slow:
        return None, "cannot find the SLOW patterns in the plugin"

    m = re.search(r"\.startsWith\(\s*[\"']([^\"']+)[\"']\s*\)", src)
    if not m:
        return None, "cannot find the factory-agent prefix rule in the plugin"
    prefix = m.group(1)

    return {"readers": readers, "prefixes": prefixes,
            "not_a_run": not_a_run, "slow": slow,
            "allowed_roles": set(s.split(":")[-1].split("/")[-1] for s in allowed),
            "prefix": prefix}, None


def norm_slow(slow):
    return sorted((p, f) for p, f in slow)


def norm_allowed_roles(roles):
    return set(roles)


if policy is not None:
    py_hook, py_err = extract_python_hook()
    if py_err:
        fail(f"check 4 (guard parity): {py_err}")
    js_plugin, js_err = extract_js_like_plugin("adapters/opencode/plugins/factory-guard.js")
    if js_err:
        fail(f"check 4 (guard parity): {js_err}")
    pi_ext, pi_err = extract_js_like_plugin("adapters/pi/extensions/factory.ts")
    if pi_err:
        fail(f"check 4 (guard parity): {pi_err}")
    if py_hook and js_plugin and pi_ext:
        policy_slow = sorted((p["pattern"], p["flags"]) for p in policy.get("slow", []))
        if norm_slow(py_hook["slow"]) != norm_slow(policy_slow):
            fail("check 4 (guard parity): SLOW patterns in plugins/factory/hooks/guard_slow_checks.py differ from the policy")
        if norm_slow(js_plugin["slow"]) != norm_slow(policy_slow):
            fail("check 4 (guard parity): SLOW patterns in adapters/opencode/plugins/factory-guard.js differ from the policy")
        policy_readers = set(policy.get("readers", []))
        policy_prefixes = set(policy.get("prefixes", []))
        if py_hook["readers"] != policy_readers:
            fail("check 4 (guard parity): READERS in the guard hook differ from the policy")
        if py_hook["prefixes"] != policy_prefixes:
            fail("check 4 (guard parity): PREFIXES in the guard hook differ from the policy")
        if js_plugin["readers"] != policy_readers:
            fail("check 4 (guard parity): READERS in the plugin differ from the policy")
        if js_plugin["prefixes"] != policy_prefixes:
            fail("check 4 (guard parity): PREFIXES in the plugin differ from the policy")
        policy_not = policy.get("not_a_run", {})
        policy_not = (policy_not.get("pattern"), policy_not.get("flags", ""))
        if py_hook["not_a_run"] != policy_not:
            fail("check 4 (guard parity): NOT_A_RUN in the guard hook differs from the policy")
        if js_plugin["not_a_run"] != policy_not:
            fail("check 4 (guard parity): NOT_A_RUN in the plugin differs from the policy")
        policy_roles = set(a.split(":")[-1].split("/")[-1] for a in policy.get("allowed", []))
        if norm_allowed_roles(py_hook["allowed_roles"]) != norm_allowed_roles(policy_roles):
            fail("check 4 (guard parity): allowed roles in the guard hook differ from the policy")
        if norm_allowed_roles(js_plugin["allowed_roles"]) != norm_allowed_roles(policy_roles):
            fail("check 4 (guard parity): allowed roles in the plugin differ from the policy")
        policy_prefixes_rule = set(policy.get("agent_prefixes", []))
        if py_hook["prefix"] not in policy_prefixes_rule:
            fail("check 4 (guard parity): the guard hook's agent prefix is not in the policy's agent_prefixes")
        if js_plugin["prefix"] not in policy_prefixes_rule:
            fail("check 4 (guard parity): the plugin's agent prefix is not in the policy's agent_prefixes")
        if norm_slow(pi_ext["slow"]) != norm_slow(policy_slow):
            fail("check 4 (guard parity): SLOW patterns in adapters/pi/extensions/factory.ts differ from the policy")
        if pi_ext["readers"] != policy_readers:
            fail("check 4 (guard parity): READERS in adapters/pi/extensions/factory.ts differ from the policy")
        if pi_ext["prefixes"] != policy_prefixes:
            fail("check 4 (guard parity): PREFIXES in adapters/pi/extensions/factory.ts differ from the policy")
        if pi_ext["not_a_run"] != policy_not:
            fail("check 4 (guard parity): NOT_A_RUN in adapters/pi/extensions/factory.ts differs from the policy")
        if norm_allowed_roles(pi_ext["allowed_roles"]) != norm_allowed_roles(policy_roles):
            fail("check 4 (guard parity): allowed roles in the Pi extension differ from the policy")
        if pi_ext["prefix"] not in policy_prefixes_rule:
            fail("check 4 (guard parity): the Pi extension's agent prefix is not in the policy's agent_prefixes")
        if not (policy_prefixes_rule == {"factory:", "factory/"}):
            fail("check 4 (guard parity): the policy's agent_prefixes must be {\"factory:\", \"factory/\"}")

# --- check 5: leakage
# Hard harness-path/command references (word-boundary irrelevant, stripped of CLAUDE.md).
BANNED = [".claude/", ".claude/worktrees/", "claude -p", "EnterWorktree", "ExitWorktree",
          "TaskStop", "SendMessage", "AskUserQuestion", "~/.claude", "hooks.json",
          "PreToolUse", "/code-review", "/security-review", "claude", "Claude"]
# Unambiguous Claude-only tool names. Case-sensitive on purpose: the neutral bodies
# use "Read"/"Write"/"Edit" as sentence-initial verbs, which are always legal, so
# only unambiguous names (capitalized camelCase tool ids, "Bash", "Bash tool") are banned.
TOOL_BANS = ["Bash tool", "Bash", "Agent", "Skill", "Grep", "Glob", "NotebookEdit",
             "TodoWrite", "ToolSearch", "TaskCreate", "TaskUpdate", "WebFetch",
             "WebSearch", "TaskStop", "SendMessage", "AskUserQuestion",
             "EnterWorktree", "ExitWorktree"]
# The two byte-identical template files are exempt from the tool-name bans: they must
# stay byte-identical to the Claude plugin copies, which carry that one Claude-flavored
# section (report-format.md line 16). They are still scanned for the hard bans.
PINNED_TEMPLATES = {"skills/factory-build/report-format.md",
                    "skills/factory-build/plan-template.md"}

# The Pi adapter additionally bans OpenCode/plugin references that would mean its
# definitions leaked from the OpenCode adapter, or that Pi has no equivalent of.
PI_BANNED = ["opencode", "~/.config/opencode", "OPENCODE_CONFIG_DIR", "Plugin.define",
             "sessionID", "<background-result>", "question tool"]

for adapter_rel, banned_list in (("adapters/opencode", BANNED),
                                 ("adapters/pi", BANNED + PI_BANNED)):
    adapter_dir = ROOT / adapter_rel
    for p in sorted(adapter_dir.rglob("*")):
        if p.is_symlink() or p.is_file():
            try:
                text = p.read_text(encoding="utf-8", errors="strict")
            except OSError as e:
                fail(f"check 5 (leakage): cannot read {p.relative_to(ROOT)}: {e}")
                continue
            rel = p.relative_to(adapter_dir).as_posix()
            pinned = rel in PINNED_TEMPLATES
            # whitelisted repo guidance filename
            text_stripped = re.sub(r"CLAUDE\.md", "", text, flags=re.I)
            reported = False
            for banned in banned_list:
                m = re.search(re.escape(banned), text_stripped, re.I)
                if m:
                    line_no = text_stripped.count("\n", 0, m.start()) + 1
                    fail(f"check 5 (leakage): {p.relative_to(ROOT)}:{line_no} contains banned reference \"{banned}\"")
                    reported = True
                    break
            if reported or pinned:
                continue  # one failure per file; pinned templates are exempt from tool-name bans
            for banned in TOOL_BANS:
                m = re.search(r"(?<![A-Za-z0-9_])" + re.escape(banned) + r"(?![A-Za-z0-9_])", text_stripped)
                if m:
                    line_no = text_stripped.count("\n", 0, m.start()) + 1
                    fail(f"check 5 (leakage): {p.relative_to(ROOT)}:{line_no} contains banned reference \"{banned}\"")
                    break

for cmd_name in ("factory-build.md", "factory-epic.md"):
    for cmd in (ROOT / "adapters/opencode/commands" / cmd_name,
                ROOT / "adapters/pi/prompts" / cmd_name):
        if cmd.exists():
            text = cmd.read_text(encoding="utf-8")
            rel = cmd.relative_to(ROOT).as_posix()
            if ".worktrees/" not in text:
                fail(f"check 5 (leakage): {rel} must mention .worktrees/")
            if ".claude/worktrees/" in text:
                fail(f"check 5 (leakage): {rel} must not mention .claude/worktrees/")

# the Pi epic skill is the skill-form twin of the /factory-epic prompt: it must
# exist and carry the worktree rule, like the entry-point commands
pi_epic_skill = ROOT / "adapters/pi/skills/epic/SKILL.md"
if not pi_epic_skill.exists():
    fail("check 5 (leakage): adapters/pi/skills/epic/SKILL.md is missing")
elif ".worktrees/" not in pi_epic_skill.read_text(encoding="utf-8"):
    fail("check 5 (leakage): adapters/pi/skills/epic/SKILL.md must mention .worktrees/")

# --- check 6: plugin contract
js = ROOT / "adapters/opencode/plugins/factory-guard.js"
if not js.exists():
    fail("check 6 (plugin contract): adapters/opencode/plugins/factory-guard.js is missing")
else:
    src = read_text("adapters/opencode/plugins/factory-guard.js")
    default_export = re.search(r"export\s+default\s*[{(]", src)
    id_match = re.search(r"id\s*:\s*[\"']([^\"'\s][^\"']*)[\"']", src)
    has_setup = re.search(r"\bsetup\s*\(", src)
    has_define = re.search(r"Plugin\.define\s*\(", src)
    if not default_export and not has_define:
        fail("check 6 (plugin contract): the plugin must default-export an object (or use Plugin.define)")
    if not id_match:
        fail("check 6 (plugin contract): the plugin must carry a non-empty id")
    if not has_setup and not has_define:
        fail("check 6 (plugin contract): the plugin must carry a setup() function or Plugin.define")

ext = ROOT / "adapters/pi/extensions/factory.ts"
if not ext.exists():
    fail("check 6 (extension contract): adapters/pi/extensions/factory.ts is missing")
else:
    src = read_text("adapters/pi/extensions/factory.ts")
    if not re.search(r"export\s+default\s+function", src):
        fail("check 6 (extension contract): the Pi extension must default-export a function")
    if "pi.registerTool(" not in src:
        fail("check 6 (extension contract): the Pi extension must register the factory-subagent tool")
    if not re.search(r"pi\.on\(\s*[\"']tool_call[\"']", src):
        fail("check 6 (extension contract): the Pi extension must carry the tool_call guard handler")

# --- check 7: usage-report marked Claude-only
report = ROOT / "tools/usage-report.py"
if not report.exists():
    fail("check 7 (Claude-only tooling): tools/usage-report.py is missing")
else:
    text = report.read_text(encoding="utf-8", errors="strict")
    m = re.search(r"\"\"\"(.*?)\"\"\"", text, re.S)
    docstring = m.group(1) if m else ""
    if "Claude-only: no OpenCode or Pi equivalent" not in docstring:
        fail("check 7 (Claude-only tooling): tools/usage-report.py docstring must carry the line \"Claude-only: no OpenCode or Pi equivalent.\"")
readme = ROOT / "README.md"
if not readme.exists():
    fail("check 7 (Claude-only tooling): README.md is missing")
else:
    head = readme.read_text(encoding="utf-8", errors="strict")
    m = re.search(r"^## Tools\s*$(.*?)(?=^## )", head, re.M | re.S)
    section = m.group(1) if m else ""
    if not section:
        fail("check 7 (Claude-only tooling): README.md has no ## Tools section")
    else:
        marked = [ln for ln in section.splitlines() if "usage-report" in ln and re.search(r"Claude-only", ln, re.I)]
        if not marked:
            fail("check 7 (Claude-only tooling): README.md's Tools section must mark usage-report.py as Claude-only")

if failures:
    for f in failures:
        print(f"FAIL: {f}", file=sys.stderr)
    print(f"check-sync: {len(failures)} failure(s)", file=sys.stderr)
    sys.exit(1)

print("check-sync: OK")
sys.exit(0)
PY
