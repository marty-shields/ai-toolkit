#!/usr/bin/env bash
# test-check-sync.sh — tests for scripts/check-sync.sh.
#
# Builds a fixture tree from the real repo (minus .git) and asserts that the
# checker passes on the clean tree and fails on each breakage class:
#   (a) the real repo passes (run in place, no fixture)
#   (b) core report-format.md drifts from the Claude copy  -> fail
#   (c) the adapter carries a Claude-specific reference     -> fail
#   (d) the adapter plugin is missing its id                -> fail
#   (e) the adapter is missing one of the 8 stage agents    -> fail
#   (f) core plan-template.md drifts from the Claude copy   -> fail
#   (g) the adapter is missing its report-format.md         -> fail
#   (h) an adapter agent body drifts from the core body     -> fail
#   (i) the slow-check policy drifts from the guards        -> fail
#   (j) a command forgets to mention .worktrees/            -> fail
#   (k) a command mentions .claude/worktrees/               -> fail
#   (l) the adapter plugin drops setup()                    -> fail
#   (m) the adapter plugin using Plugin.define passes       -> pass
#   (n) tools/usage-report.py loses the Claude-only marker  -> fail
#   (o) README.md loses its ## Tools section                -> fail
#   (p) the adapter leaks a Bash tool reference             -> fail
#   (q) install.sh installs into a temp config dir          -> pass (and idempotent)
#   (r) the Pi adapter is missing a stage agent             -> fail
#   (s) a Pi agent body drifts from the core body           -> fail
#   (t) the Pi guard policy drifts                          -> fail
#   (u) the Pi extension drops its default export           -> fail
#   (v) the Pi adapter leaks an OpenCode reference          -> fail
#   (w) a Pi prompt forgets to mention .worktrees/          -> fail
#   (x) the Pi install.sh installs into a temp agent dir    -> pass (and idempotent)
#   (y) core/plan/plan-template.md drifts from the plugin
#       copy                                                 -> fail
#   (z) the Pi epic skill is missing                        -> fail
#   (aa) the Pi epic skill forgets to mention .worktrees/  -> fail
#   (bb) the Pi epic skill leaks a banned reference        -> fail
#   (cc) the Pi install.sh installs the epic skill         -> pass (and idempotent)
#
# Exits nonzero if any assertion fails. Usage: bash scripts/test-check-sync.sh
set -uo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
CHECKER="$REPO/scripts/check-sync.sh"
FIX="$(mktemp -d /tmp/check-sync-test.XXXXXX)"
trap 'rm -rf "$FIX"' EXIT

failures=0

pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1"; failures=$((failures + 1)); }

expect_pass() {
  local label="$1"; shift
  local out
  out="$(bash "$CHECKER" "$@" 2>&1)"
  local code=$?
  if [ "$code" -eq 0 ]; then pass "$label"
  else fail "$label (exit $code): $out"; fi
}

expect_fail() {
  local label="$1"; shift
  local pattern="$1"; shift
  local out
  out="$(bash "$CHECKER" "$@" 2>&1)"
  local code=$?
  if [ "$code" -ne 0 ] && printf '%s\n' "$out" | grep -qF -- "$pattern"; then
    pass "$label"
  elif [ "$code" -ne 0 ]; then
    fail "$label (exit $code, expected a message matching \"$pattern\"): $out"
  else
    fail "$label (checker unexpectedly passed): $out"
  fi
}

make_fixture() {
  local dst="$FIX/tree"
  mkdir -p "$dst"
  (cd "$REPO" && tar --exclude=./.git -cf - .) | tar -xf - -C "$dst"
  printf '%s' "$dst"
}

# --- (a) real repo passes, run in place
printf 'test-check-sync: (a) real repo passes\n'
expect_pass "(a) scripts/check-sync.sh passes on the real repo" "$REPO"

# --- (b) drifted core report-format
printf 'test-check-sync: (b) drifted core report-format fails\n'
fixture="$(make_fixture)"
printf '\n\ndrift\n' >> "$fixture/core/factory/report-format.md"
expect_fail "(b) drifted core report-format is caught" "report-format.md differs" "$fixture"

# --- (c) Claude-specific reference in the adapter
printf 'test-check-sync: (c) banned reference in the adapter fails\n'
fixture="$(make_fixture)"
printf '\nSee the old .claude/ path for reference.\n' >> "$fixture/adapters/opencode/commands/factory-build.md"
expect_fail "(c) banned reference in the adapter is caught" "banned reference" "$fixture"

# --- (d) plugin missing id
printf 'test-check-sync: (d) plugin missing id fails\n'
fixture="$(make_fixture)"
sed -i '/^  id: /d' "$fixture/adapters/opencode/plugins/factory-guard.js"
expect_fail "(d) plugin missing id is caught" "non-empty id" "$fixture"

# --- (e) adapter missing an agent
printf 'test-check-sync: (e) adapter missing an agent fails\n'
fixture="$(make_fixture)"
rm "$fixture/adapters/opencode/agents/factory/resolver.md"
expect_fail "(e) missing agent is caught" "resolver.md is missing" "$fixture"

# --- (f) drifted core plan-template
printf 'test-check-sync: (f) drifted core plan-template fails\n'
fixture="$(make_fixture)"
printf '\n\ndrift\n' >> "$fixture/core/factory/plan-template.md"
expect_fail "(f) drifted core plan-template is caught" "plan-template.md differs" "$fixture"

# --- (g) adapter missing report-format.md
printf 'test-check-sync: (g) missing adapter report-format.md fails\n'
fixture="$(make_fixture)"
rm "$fixture/adapters/opencode/skills/factory-build/report-format.md"
expect_fail "(g) missing adapter report-format.md is caught" "report-format.md is missing" "$fixture"

# --- (h) adapter agent body drifts from core
printf 'test-check-sync: (h) drifted adapter agent body fails\n'
fixture="$(make_fixture)"
printf '\ndrift\n' >> "$fixture/adapters/opencode/agents/factory/resolver.md"
expect_fail "(h) drifted adapter agent body is caught" "body differs from core/factory/agents/resolver.body.md" "$fixture"

# --- (i) slow-check policy drifts from the guards
printf 'test-check-sync: (i) policy drift fails\n'
fixture="$(make_fixture)"
python3 - "$fixture/core/factory/policy/slow-checks.json" <<'FIXTURE_PY'
import json, sys
p = sys.argv[1]
data = json.load(open(p))
data["readers"] = [r for r in data["readers"] if r != "git"]
json.dump(data, open(p, "w"), indent=2)
FIXTURE_PY
expect_fail "(i) policy drift is caught" "READERS in the guard hook differ" "$fixture"

# --- (j) command forgets to mention .worktrees/
printf 'test-check-sync: (j) command missing .worktrees/ fails\n'
fixture="$(make_fixture)"
python3 - "$fixture/adapters/opencode/commands/factory-build.md" <<'FIXTURE_PY'
import sys
p = sys.argv[1]
s = open(p).read().replace(".worktrees/", "the worktrees folder")
open(p, "w").write(s)
FIXTURE_PY
expect_fail "(j) command missing .worktrees/ is caught" "must mention .worktrees/" "$fixture"

# --- (k) command mentions .claude/worktrees/
printf 'test-check-sync: (k) command mentioning .claude/worktrees/ fails\n'
fixture="$(make_fixture)"
printf '\nSee .claude/worktrees/ for the old layout.\n' >> "$fixture/adapters/opencode/commands/factory-build.md"
expect_fail "(k) command mentioning .claude/worktrees/ is caught" "must not mention" "$fixture"

# --- (l) plugin drops setup()
printf 'test-check-sync: (l) plugin missing setup() fails\n'
fixture="$(make_fixture)"
sed -i '/async setup(/d' "$fixture/adapters/opencode/plugins/factory-guard.js"
expect_fail "(l) plugin missing setup() is caught" "setup() function" "$fixture"

# --- (m) plugin using Plugin.define passes
printf 'test-check-sync: (m) Plugin.define positive variant passes\n'
fixture="$(make_fixture)"
python3 - "$fixture/adapters/opencode/plugins/factory-guard.js" <<'FIXTURE_PY'
import sys
p = sys.argv[1]
s = open(p).read()
assert s.count("export default {") == 1
s = s.replace("export default {", "Plugin.define({", 1)
assert s.rstrip().endswith("};")
s = s.rstrip()[:-2] + "});\n"
open(p, "w").write(s)
FIXTURE_PY
expect_pass "(m) Plugin.define positive variant passes" "$fixture"

# --- (n) usage-report loses the Claude-only docstring marker
printf 'test-check-sync: (n) usage-report marker loss fails\n'
fixture="$(make_fixture)"
python3 - "$fixture/tools/usage-report.py" <<'FIXTURE_PY'
import sys
p = sys.argv[1]
s = open(p).read()
marker = "Claude-only: no OpenCode or Pi equivalent"
assert marker in s
s = s.replace(marker, "An unrelated note")
open(p, "w").write(s)
FIXTURE_PY
expect_fail "(n) usage-report marker loss is caught" "docstring must carry" "$fixture"

# --- (o) README loses its ## Tools section
printf 'test-check-sync: (o) README missing ## Tools section fails\n'
fixture="$(make_fixture)"
python3 - "$fixture/README.md" <<'FIXTURE_PY'
import sys
p = sys.argv[1]
s = open(p).read()
head, sep, _tail = s.partition("\n## Tools")
assert sep, "no ## Tools section found in fixture README"
open(p, "w").write(head)
FIXTURE_PY
expect_fail "(o) README missing ## Tools section is caught" "has no ## Tools section" "$fixture"

# --- (p) adapter leaks a Bash tool reference
printf 'test-check-sync: (p) Bash leakage in the adapter fails\n'
fixture="$(make_fixture)"
printf '\nRun it with Bash.\n' >> "$fixture/adapters/opencode/skills/factory-build/SKILL.md"
expect_fail "(p) Bash leakage in the adapter is caught" "banned reference \"Bash\"" "$fixture"

# --- (q) install.sh end-to-end: files land, then re-run is idempotent
printf 'test-check-sync: (q) install.sh installs into a temp config dir\n'
fixture_install="$FIX/installed"
rm -rf "$fixture_install"
if out="$(OPENCODE_CONFIG_DIR="$fixture_install" bash "$REPO/adapters/opencode/install.sh" 2>&1)"; then
  missing=0
  for f in agents/factory/implementer.md agents/factory/verifier.md agents/factory/review-quality.md agents/factory/review-tests.md agents/factory/review-requirements.md agents/factory/review-security.md agents/factory/resolver.md agents/factory/pr-opener.md commands/factory-build.md commands/factory-epic.md skills/factory-build/SKILL.md skills/factory-build/report-format.md skills/factory-build/plan-template.md skills/plan/SKILL.md skills/plan/plan-template.md plugins/factory-guard.js; do
    if [ ! -f "$fixture_install/$f" ]; then printf '  missing installed file: %s\n' "$f"; missing=1; fi
  done
  if [ "$missing" -eq 0 ] && cmp -s "$REPO/core/factory/report-format.md" "$fixture_install/skills/factory-build/report-format.md" && cmp -s "$REPO/core/factory/plan-template.md" "$fixture_install/skills/factory-build/plan-template.md" && cmp -s "$REPO/core/plan/plan-template.md" "$fixture_install/skills/plan/plan-template.md"; then
    second="$(OPENCODE_CONFIG_DIR="$fixture_install" bash "$REPO/adapters/opencode/install.sh" 2>&1)"
    if [ $? -eq 0 ] && printf '%s' "$second" | grep -qF "unchanged:"; then
      pass "(q) install.sh installs into a temp config dir (and is idempotent)"
    else
      fail "(q) install.sh re-run was not a clean unchanged-pass: $second"
    fi
  else
    fail "(q) install.sh did not install the expected files or content"
  fi
else
  fail "(q) install.sh exited nonzero on a clean temp dir: $out"
fi

# --- (r) Pi adapter missing a stage agent
printf 'test-check-sync: (r) missing Pi agent fails\n'
fixture="$(make_fixture)"
rm "$fixture/adapters/pi/agents/factory-resolver.md"
expect_fail "(r) missing Pi agent is caught" "adapters/pi/agents/factory-resolver.md is missing" "$fixture"

# --- (s) Pi agent body drifts from core
printf 'test-check-sync: (s) drifted Pi agent body fails\n'
fixture="$(make_fixture)"
printf '\ndrift\n' >> "$fixture/adapters/pi/agents/factory-resolver.md"
expect_fail "(s) drifted Pi agent body is caught" "adapters/pi/agents/factory-resolver.md body differs from core/factory/agents/resolver.body.md" "$fixture"

# --- (t) Pi guard policy drifts
printf 'test-check-sync: (t) Pi guard policy drift fails\n'
fixture="$(make_fixture)"
sed -i 's/"git",//' "$fixture/adapters/pi/extensions/factory.ts"
expect_fail "(t) Pi guard policy drift is caught" "READERS in adapters/pi/extensions/factory.ts differ" "$fixture"

# --- (u) Pi extension drops its default export
printf 'test-check-sync: (u) Pi extension missing default export fails\n'
fixture="$(make_fixture)"
sed -i '/^export default function factory/d' "$fixture/adapters/pi/extensions/factory.ts"
expect_fail "(u) Pi extension missing default export is caught" "must default-export a function" "$fixture"

# --- (v) Pi adapter leaks an OpenCode reference
printf 'test-check-sync: (v) OpenCode leakage in the Pi adapter fails\n'
fixture="$(make_fixture)"
printf '\nSee the OpenCode adapter for comparison.\n' >> "$fixture/adapters/pi/prompts/factory-build.md"
expect_fail "(v) OpenCode leakage in the Pi adapter is caught" "banned reference" "$fixture"

# --- (w) Pi prompt forgets to mention .worktrees/
printf 'test-check-sync: (w) Pi prompt missing .worktrees/ fails\n'
fixture="$(make_fixture)"
python3 - "$fixture/adapters/pi/prompts/factory-build.md" <<'FIXTURE_PY'
import sys
p = sys.argv[1]
s = open(p).read().replace(".worktrees/", "the worktrees folder")
open(p, "w").write(s)
FIXTURE_PY
expect_fail "(w) Pi prompt missing .worktrees/ is caught" "adapters/pi/prompts/factory-build.md must mention .worktrees/" "$fixture"

# --- (x) Pi install.sh end-to-end: files land, then re-run is idempotent
printf 'test-check-sync: (x) pi install.sh installs into a temp agent dir\n'
fixture_pi_install="$FIX/pi-installed"
rm -rf "$fixture_pi_install"
if out="$(PI_CONFIG_DIR="$fixture_pi_install" bash "$REPO/adapters/pi/install.sh" 2>&1)"; then
  missing=0
  for f in agents/factory-implementer.md agents/factory-verifier.md agents/factory-review-quality.md agents/factory-review-tests.md agents/factory-review-requirements.md agents/factory-review-security.md agents/factory-resolver.md agents/factory-pr-opener.md agents/factory-builder.md prompts/factory-build.md prompts/factory-epic.md skills/factory-build/SKILL.md skills/factory-build/report-format.md skills/factory-build/plan-template.md skills/plan/SKILL.md skills/plan/plan-template.md skills/epic/SKILL.md skills/epic/plan-template.md extensions/factory.ts; do
    if [ ! -f "$fixture_pi_install/$f" ]; then printf '  missing installed file: %s\n' "$f"; missing=1; fi
  done
  if [ "$missing" -eq 0 ] && cmp -s "$REPO/core/factory/report-format.md" "$fixture_pi_install/skills/factory-build/report-format.md" && cmp -s "$REPO/core/factory/plan-template.md" "$fixture_pi_install/skills/factory-build/plan-template.md" && cmp -s "$REPO/core/plan/plan-template.md" "$fixture_pi_install/skills/plan/plan-template.md" && cmp -s "$REPO/core/factory/plan-template.md" "$fixture_pi_install/skills/epic/plan-template.md"; then
    second="$(PI_CONFIG_DIR="$fixture_pi_install" bash "$REPO/adapters/pi/install.sh" 2>&1)"
    if [ $? -eq 0 ] && printf '%s' "$second" | grep -qF "unchanged:"; then
      pass "(x) pi install.sh installs into a temp agent dir (and is idempotent)"
    else
      fail "(x) pi install.sh re-run was not a clean unchanged-pass: $second"
    fi
  else
    fail "(x) pi install.sh did not install the expected files or content"
  fi
else
  fail "(x) pi install.sh exited nonzero on a clean temp dir: $out"
fi

# --- (y) drifted core plan-skill template
printf 'test-check-sync: (y) drifted core/plan plan-template fails\n'
fixture="$(make_fixture)"
printf '\n\ndrift\n' >> "$fixture/core/plan/plan-template.md"
expect_fail "(y) drifted core/plan plan-template is caught" "core/plan/plan-template.md differs" "$fixture"

# --- (z) Pi epic skill missing
printf 'test-check-sync: (z) missing Pi epic skill fails\n'
fixture="$(make_fixture)"
rm "$fixture/adapters/pi/skills/epic/SKILL.md"
expect_fail "(z) missing Pi epic skill is caught" "adapters/pi/skills/epic/SKILL.md is missing" "$fixture"

# --- (aa) Pi epic skill forgets .worktrees/
printf 'test-check-sync: (aa) Pi epic skill missing .worktrees/ fails\n'
fixture="$(make_fixture)"
python3 - "$fixture/adapters/pi/skills/epic/SKILL.md" <<'FIXTURE_PY'
import sys
p = sys.argv[1]
s = open(p).read().replace(".worktrees/", "the worktrees folder")
open(p, "w").write(s)
FIXTURE_PY
expect_fail "(aa) Pi epic skill missing .worktrees/ is caught" "adapters/pi/skills/epic/SKILL.md must mention .worktrees/" "$fixture"

# --- (bb) Pi epic skill leaks a banned reference
printf 'test-check-sync: (bb) banned reference in the Pi epic skill fails\n'
fixture="$(make_fixture)"
printf '\nSee the OpenCode adapter for comparison.\n' >> "$fixture/adapters/pi/skills/epic/SKILL.md"
expect_fail "(bb) banned reference in the Pi epic skill is caught" "banned reference" "$fixture"

# --- (cc) Pi install.sh installs the epic skill (the (x) file list covers it;
#         asserted here explicitly so the epic pair cannot silently drop out)
printf 'test-check-sync: (cc) pi install.sh installs the epic skill\n'
fixture_pi_install_cc="$FIX/pi-installed-cc"
rm -rf "$fixture_pi_install_cc"
if out="$(PI_CONFIG_DIR="$fixture_pi_install_cc" bash "$REPO/adapters/pi/install.sh" 2>&1)"; then
  if [ -f "$fixture_pi_install_cc/skills/epic/SKILL.md" ] && cmp -s "$REPO/adapters/pi/skills/epic/SKILL.md" "$fixture_pi_install_cc/skills/epic/SKILL.md" && cmp -s "$REPO/core/factory/plan-template.md" "$fixture_pi_install_cc/skills/epic/plan-template.md"; then
    pass "(cc) pi install.sh installs the epic skill"
  else
    fail "(cc) pi install.sh did not install the epic skill correctly: $out"
  fi
else
  fail "(cc) pi install.sh exited nonzero on a clean temp dir: $out"
fi

printf '\ntest-check-sync: %d assertion failure(s)\n' "$failures"
[ "$failures" -eq 0 ]
