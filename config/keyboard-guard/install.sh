#!/bin/bash
# ~/dotfiles/config/keyboard-guard/install.sh
# Installs keyboard-guard: a tiny root helper that turns the built-in keyboard off while an
# external USB/Bluetooth keyboard is connected (NotchDock Settings > Keyboard switches it).
# Needs your password once. Log: /var/log/keyboard-guard.log
#   --uninstall   remove it (the built-in keyboard always works again)
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
BIN=/usr/local/libexec/keyboard-guard
PLIST=/Library/LaunchDaemons/com.eric.keyboard-guard.plist

if [[ "${1:-}" == "--uninstall" ]]; then
  sudo launchctl bootout system/com.eric.keyboard-guard 2>/dev/null || true
  sudo rm -f "$PLIST" "$BIN"; echo "keyboard-guard removed"; exit 0
fi

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
swiftc -O "$D/main.swift" -o "$TMP/keyboard-guard"
sudo mkdir -p /usr/local/libexec /Users/Shared/notchdock
sudo chmod 777 /Users/Shared/notchdock
sudo install -o root -g wheel -m 755 "$TMP/keyboard-guard" "$BIN"
sudo install -o root -g wheel -m 644 "$D/packaging/com.eric.keyboard-guard.plist" "$PLIST"
sudo launchctl bootout system/com.eric.keyboard-guard 2>/dev/null || true
sleep 1
sudo launchctl bootstrap system "$PLIST"
echo "keyboard-guard installed and running"
