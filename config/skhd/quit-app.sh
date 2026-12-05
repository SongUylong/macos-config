#!/bin/bash
# Opt+Q: quit the app that owns the focused window (it stops running, not just hides).
# The quit is the normal one, so an app with unsaved work can still ask to save.
# Terminals and Finder are the exception: there only the window is closed, because quitting
# the terminal app would kill every other terminal session too.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
read -r pid app < <(yabai -m query --windows --window 2>/dev/null | jq -r '"\(.pid) \(.app)"')
[ -z "$pid" ] || [ "$pid" = null ] && exit 0
case "$app" in
  kitty|Ghostty|WezTerm|wezterm-gui|Terminal|iTerm2|Finder) yabai -m window --close; exit 0 ;;
esac
osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).terminate" >/dev/null 2>&1
