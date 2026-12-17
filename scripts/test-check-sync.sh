#!/usr/bin/env bash
# test-check-sync.sh — tests for scripts/check-sync.sh.
#
# Builds a fixture tree from the real repo (minus .git) and asserts that the
# checker passes on the clean tree and fails on each of the five breakage
# classes:
#   (a) the real repo passes (run in place, no fixture)
#   (b) core report-format.md drifts from the Claude copy  -> fail
#   (c) the adapter carries a Claude-specific reference     -> fail
#   (d) the adapter plugin is missing its id                -> fail
#   (e) the adapter is missing one of the 8 stage agents    -> fail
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

printf '\ntest-check-sync: %d assertion failure(s)\n' "$failures"
[ "$failures" -eq 0 ]
