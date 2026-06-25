#!/usr/bin/env bash
# install.sh -- set up the Claude Chrome extension -> Cursor integration.
#
# Installs three things that were created together and depend on each other:
#   1. the helper command  ~/.local/bin/claude-current-tab  (the engine)
#   2. the Global Cursor rule      ~/.cursor/rules/use-claude-chrome-extension.mdc
#   3. the Cursor slash command    ~/.cursor/commands/use-claude-extension.md
#
# Safe to re-run. Idempotent. macOS only.
set -euo pipefail

# Resolve this script's directory so it works from anywhere (repo root or cursor/).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

HELPER_SRC="$SCRIPT_DIR/bin/claude-current-tab.zsh"
RULE_SRC="$SCRIPT_DIR/rules/use-claude-chrome-extension.mdc"
CMD_SRC="$SCRIPT_DIR/commands/use-claude-extension.md"

# Fall back to a repo-root copy of the helper if the bundled one is absent.
if [[ ! -f "$HELPER_SRC" && -f "$SCRIPT_DIR/../claude-current-tab.zsh" ]]; then
  HELPER_SRC="$SCRIPT_DIR/../claude-current-tab.zsh"
fi

for f in "$HELPER_SRC" "$RULE_SRC" "$CMD_SRC"; do
  [[ -f "$f" ]] || { echo "ERROR: missing required file: $f" >&2; exit 1; }
done

BIN_DIR="$HOME/.local/bin"
RULES_DIR="$HOME/.cursor/rules"
CMDS_DIR="$HOME/.cursor/commands"
mkdir -p "$BIN_DIR" "$RULES_DIR" "$CMDS_DIR"

# 1. helper command (symlink so future edits to the script are picked up)
chmod +x "$HELPER_SRC"
ln -sf "$HELPER_SRC" "$BIN_DIR/claude-current-tab"
echo "installed helper:  $BIN_DIR/claude-current-tab -> $HELPER_SRC"

# 2. Global Cursor rule
cp "$RULE_SRC" "$RULES_DIR/"
echo "installed rule:    $RULES_DIR/$(basename "$RULE_SRC")"

# 3. Cursor slash command
cp "$CMD_SRC" "$CMDS_DIR/"
echo "installed command: $CMDS_DIR/$(basename "$CMD_SRC")"

echo
echo "Done. Next steps:"
echo "  1. Grant macOS Accessibility permission to Cursor (and your terminal app)."
echo "     System Settings -> Privacy & Security -> Accessibility"
echo "  2. Reload/restart Cursor so it picks up the new rule and command."
echo "  3. Verify:  ~/.local/bin/claude-current-tab --print-context"
