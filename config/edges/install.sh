#!/bin/bash
# ~/dotfiles/config/edges/install.sh
# Builds Edges (our light window-outline drawer), installs it to ~/Applications, starts it at
# login. It replaced JankyBorders (borders), which was uninstalled on 2026-11-30. Look is set by
# the arguments in packaging/com.eric.edges.plist (width, radius, active_color, inactive_color, ...).
#   --uninstall   remove Edges
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/Edges.app"
AGENT="$HOME/Library/LaunchAgents/com.eric.edges.plist"
U="gui/$(id -u)"

if [[ "${1:-}" == "--uninstall" ]]; then
  launchctl bootout "$U/com.eric.edges" 2>/dev/null || true
  rm -f "$AGENT"; rm -rf "$APP"
  echo "Edges removed (borders is no longer installed: brew install felixkratz/formulae/borders)"
  exit 0
fi

# 1. Build and bundle
(cd "$D" && swift build -c release)
mkdir -p "$APP/Contents/MacOS"
cp "$D/.build/release/Edges" "$APP/Contents/MacOS/Edges"
cp "$D/packaging/Info.plist" "$APP/Contents/Info.plist"
# Stable signature so the Accessibility grant survives rebuilds. Override with EDGES_SIGN.
ID="${EDGES_SIGN:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/{print $2; exit}')}"
codesign -s "${ID:--}" --force --timestamp=none "$APP"

# 2. Start at login
mkdir -p "$(dirname "$AGENT")"
sed "s|/Users/[^/]*/Applications|$HOME/Applications|" "$D/packaging/com.eric.edges.plist" > "$AGENT"
launchctl bootout "$U/com.eric.edges" 2>/dev/null || true
sleep 1
launchctl bootstrap "$U" "$AGENT"
echo "Edges installed and running (first run: allow it under Privacy & Security -> Accessibility)"
