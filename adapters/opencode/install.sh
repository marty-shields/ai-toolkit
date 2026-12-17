#!/usr/bin/env bash
# Install the factory adapter into the OpenCode config directory.
# Idempotent: run it as many times as you like; it only overwrites the files
# this adapter owns and never touches anything else.
#
# Usage: bash adapters/opencode/install.sh
set -euo pipefail

ADAPTER_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEST="${OPENCODE_CONFIG_DIR:-$HOME/.config/opencode}"

AGENTS_DIR="$DEST/agents/factory"
COMMANDS_DIR="$DEST/commands"
SKILL_DIR="$DEST/skills/factory-build"
PLUGINS_DIR="$DEST/plugins"

mkdir -p "$AGENTS_DIR" "$COMMANDS_DIR" "$SKILL_DIR" "$PLUGINS_DIR"

installed=()

# Stage agents (all live in the adapter's agents/factory/).
for f in "$ADAPTER_DIR"/agents/factory/*.md; do
  cp -f "$f" "$AGENTS_DIR/"
  installed+=("agents/factory/$(basename -- "$f")")
done

# Commands.
for f in "$ADAPTER_DIR"/commands/*.md; do
  cp -f "$f" "$COMMANDS_DIR/"
  installed+=("commands/$(basename -- "$f")")
done

# Skill files. report-format.md and plan-template.md are symlinks into the
# shared core; dereference them into real files on copy.
for f in "$ADAPTER_DIR"/skills/factory-build/*; do
  cp -Lf "$f" "$SKILL_DIR/"
  installed+=("skills/factory-build/$(basename -- "$f")")
done

# Guard plugin (self-contained, embedded patterns).
cp -f "$ADAPTER_DIR/plugins/factory-guard.js" "$PLUGINS_DIR/factory-guard.js"
installed+=("plugins/factory-guard.js")

printf 'Installed the factory adapter into %s:\n' "$DEST"
for p in "${installed[@]}"; do
  printf '  %s\n' "$p"
done
