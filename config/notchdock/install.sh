#!/bin/bash
# ~/dotfiles/config/notchdock/install.sh
# Builds NotchDock (native top bar + dock + notch file shelf), installs it to
# ~/Applications, starts it at login, hides Apple's Dock and turns SketchyBar off.
#   --no-system   only build/install the app; leave Apple's Dock and SketchyBar alone
#   --uninstall   remove NotchDock and restore Apple's Dock and SketchyBar
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/NotchDock.app"
AGENT="$HOME/Library/LaunchAgents/com.eric.notchdock.plist"
U="gui/$(id -u)"

if [[ "${1:-}" == "--uninstall" ]]; then
  launchctl bootout "$U/com.eric.notchdock" 2>/dev/null || true
  rm -f "$AGENT"; rm -rf "$APP"
  defaults delete com.apple.dock autohide-delay 2>/dev/null || true
  defaults write com.apple.dock autohide -bool false
  defaults delete com.apple.dock no-bouncing 2>/dev/null || true
  defaults delete com.apple.dock wvous-tr-corner 2>/dev/null || true
  defaults delete com.apple.dock wvous-tr-modifier 2>/dev/null || true
  killall Dock
  echo "NotchDock removed; Apple Dock restored (SketchyBar was uninstalled on 2026-11-30)"
  exit 0
fi

# 1. Build and bundle
(cd "$D" && swift build -c release)
mkdir -p "$APP/Contents/MacOS"
cp "$D/.build/release/NotchDock" "$APP/Contents/MacOS/NotchDock"
cp "$D/packaging/Info.plist" "$APP/Contents/Info.plist"
# Sign with a stable identity so macOS keeps Accessibility/Calendar/Location grants across
# rebuilds (an ad-hoc signature changes every build and resets them). Override with NOTCHDOCK_SIGN.
ID="${NOTCHDOCK_SIGN:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|NotchDock/{print $2; exit}')}"
codesign -s "${ID:--}" --force --timestamp=none "$APP"

# 2. Start at login (paths in the template are rewritten for this user)
mkdir -p "$(dirname "$AGENT")"
sed "s|/Users/[^/]*/Applications|$HOME/Applications|" "$D/packaging/com.eric.notchdock.plist" > "$AGENT"
launchctl bootout "$U/com.eric.notchdock" 2>/dev/null || true
sleep 1
launchctl bootstrap "$U" "$AGENT"

# 3. Replace Apple's Dock and SketchyBar
if [[ "${1:-}" != "--no-system" ]]; then
  defaults write com.apple.dock autohide -bool true
  defaults write com.apple.dock autohide-delay -float 1000
  defaults write com.apple.dock no-bouncing -bool true
  killall Dock
fi

echo "NotchDock installed and running"
