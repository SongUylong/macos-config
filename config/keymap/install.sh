#!/bin/bash
# Installs the login item that applies keymap.sh, and applies it now.
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
AGENT="$HOME/Library/LaunchAgents/com.eric.keymap.plist"
sed "s|/Users/[^/]*/dotfiles|$HOME/dotfiles|" "$D/com.eric.keymap.plist" > "$AGENT"
launchctl bootout "gui/$(id -u)/com.eric.keymap" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"
echo "Key remaps installed and applied"
