#!/usr/bin/env bash
# Install the Pi adapter (factory agents/prompts/extension and every skill
# under skills/) into the Pi agent directory.
# Idempotent: existing files that are byte-identical are reported as unchanged;
# files that differ are skipped and reported, never silently overwritten.
#
# Usage: bash adapters/pi/install.sh
#        PI_CONFIG_DIR=/path/to/agent-dir bash adapters/pi/install.sh
#
# The destination defaults to pi's own agent directory (~/.pi/agent, or
# $PI_CODING_AGENT_DIR when set). Restart pi (or /reload) after installing to
# pick up the new agents, prompts, skill and extension.
set -euo pipefail

ADAPTER_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEST="${PI_CONFIG_DIR:-${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}}"

die() { echo "install: error: $*" >&2; exit 1; }

# --- validate the destination -------------------------------------------------
# Expand a leading ~ for portability, then resolve the absolute path.
case "$DEST" in
  "~")     DEST="$HOME" ;;
  "~/"*)   DEST="$HOME/${DEST#~/}" ;;
  "~"*)    DEST="$HOME${DEST#~}" ;;
esac
DEST="$(readlink -m -- "$DEST" 2>/dev/null)" || die "cannot resolve destination: ${PI_CONFIG_DIR:-$DEST}"

[ -d "$DEST" ] || [ ! -e "$DEST" ] || die "destination is a file, not a directory: $DEST"
[ "$DEST" != "/" ]                 || die "refusing to install into /"
[ "$DEST" != "$HOME" ]             || die "refusing to install into the home directory (use ~/.pi/agent)"
REPO_ROOT="$(cd -- "$ADAPTER_DIR/../.." && pwd)"
[ "$DEST" != "$REPO_ROOT" ]        || die "refusing to install into the repository root"

if [ -e "$DEST" ] && [ ! -w "$DEST" ]; then
  die "destination is not writable: $DEST"
fi
PARENT="$(dirname -- "$DEST")"
[ -e "$PARENT" ] && [ ! -w "$PARENT" ] && die "parent directory is not writable: $PARENT"

AGENTS_DIR="$DEST/agents"
PROMPTS_DIR="$DEST/prompts"
EXTENSIONS_DIR="$DEST/extensions"

mkdir -p "$AGENTS_DIR" "$PROMPTS_DIR" "$EXTENSIONS_DIR"

# --- copy with warn-and-skip ---------------------------------------------------
# copy_file: 0 installed, 2 unchanged (identical), 1 skipped (differs).
installed=()
unchanged=()
kept=()

copy_file() {
  local src="$1" dest="$2" label="$3"
  local is_link
  [[ -L "$src" ]] && is_link=1 || is_link=0
  if [ -L "$dest" ] || [ -f "$dest" ]; then
    if cmp -s "$src" "$dest"; then
      unchanged+=("$label")
      return 2
    fi
    kept+=("$label")
    return 1
  fi
  if [ "$is_link" = 1 ]; then
    cp -Lf "$src" "$dest"             # dereference the shared core into a real file
  else
    cp -f "$src" "$dest"
  fi
  installed+=("$label")
  return 0
}

for f in "$ADAPTER_DIR"/agents/*.md; do
  [ -e "$f" ] || continue
  copy_file "$f" "$AGENTS_DIR/$(basename -- "$f")" "agents/$(basename -- "$f")" || true
done

for f in "$ADAPTER_DIR"/prompts/*.md; do
  [ -e "$f" ] || continue
  copy_file "$f" "$PROMPTS_DIR/$(basename -- "$f")" "prompts/$(basename -- "$f")" || true
done

for skill_dir in "$ADAPTER_DIR"/skills/*/; do
  [ -d "$skill_dir" ] || continue
  skill_name="$(basename -- "$skill_dir")"
  skill_dest="$DEST/skills/$skill_name"
  mkdir -p "$skill_dest"
  for f in "$skill_dir"*; do
    [ -e "$f" ] || continue
    copy_file "$f" "$skill_dest/$(basename -- "$f")" "skills/$skill_name/$(basename -- "$f")" || true
  done
done

copy_file "$ADAPTER_DIR/extensions/factory.ts" "$EXTENSIONS_DIR/factory.ts" "extensions/factory.ts" || true

# --- report --------------------------------------------------------------------
printf 'Installed the Pi adapter into %s:\n' "$DEST"
for p in "${installed[@]}"; do
  printf '  installed: %s\n' "$p"
done
for p in "${unchanged[@]}"; do
  printf '  unchanged: %s\n' "$p"
done
for p in "${kept[@]}"; do
  printf '  kept (content differs from the adapter): %s\n' "$p"
done

if [ "${#kept[@]}" -gt 0 ]; then
  echo
  echo "Some files were kept because the content differs from the adapter."
  echo "If you want the adapter to take over, remove those files and re-run."
  exit 1
fi

echo
echo "Restart pi (or run /reload) to pick up the new agents, prompts, skills and extension."