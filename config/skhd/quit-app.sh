#!/bin/bash
# Opt+Q: quit the app that owns the focused window (it stops running, not just hides).
# The quit is the normal one, so an app with unsaved work can still ask to save.
# Terminals and Finder are the exception: there only the window is closed, because quitting
# the terminal app would kill every other terminal session too.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
read -r pid app < <(yabai -m query --windows --window 2>/dev/null | jq -r '"\(.pid) \(.app)"')
if [ -z "$pid" ] || [ "$pid" = null ]; then
  # yabai does not see this window (Finder windows, some panels): ask macOS for the front app.
  read -r pid app < <(osascript -l JavaScript -e "ObjC.import('AppKit'); var a=\$.NSWorkspace.sharedWorkspace.frontmostApplication; a.processIdentifier + ' ' + a.localizedName.js" 2>/dev/null)
  [ -z "$pid" ] && exit 0
  nowin=1
fi
case "$app" in
  kitty|Ghostty|WezTerm|wezterm-gui|Terminal|iTerm2|Finder)
    # close just the window; Cmd+W when yabai cannot do it itself
    if [ -n "$nowin" ]; then skhd -k "cmd - w"; else yabai -m window --close || skhd -k "cmd - w"; fi
    exit 0 ;;
esac
osascript -l JavaScript -e "ObjC.import('AppKit'); \$.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).terminate" >/dev/null 2>&1
