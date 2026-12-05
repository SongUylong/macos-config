#!/bin/bash
# Lumen: a small sound and a toast when Claude Code finishes a turn or needs you, but only
# when you are not already looking at the terminal. Used by the Stop and Notification hooks.
#   claude-ping.sh done | ask
kind=${1:-done}
input=$(cat 2>/dev/null)
(
  front=$(lsappinfo info -only name "$(lsappinfo front)" 2>/dev/null | cut -d'"' -f4)
  [ "$kind" = done ] && [ "$front" = kitty ] && exit 0          # you are watching: stay quiet
  dir=$(printf '%s' "$input" | /usr/bin/python3 -c 'import sys,json,os
try: print(os.path.basename(json.load(sys.stdin).get("cwd","")))
except Exception: print("")' 2>/dev/null)
  if [ "$kind" = ask ]; then title="Claude needs you"; sound=/System/Library/Sounds/Ping.aiff
  else title="Claude finished"; sound=/System/Library/Sounds/Glass.aiff; fi
  [ "$front" != kitty ] && osascript -e "display notification \"${dir:-terminal}\" with title \"$title\"" >/dev/null 2>&1
  # respect the ALERTS mute tile (alert volume 0 = silent)
  vol=$(osascript -e 'alert volume of (get volume settings)' 2>/dev/null)
  [ "${vol:-100}" -gt 0 ] && afplay -v 0.35 "$sound" >/dev/null 2>&1
) >/dev/null 2>&1 &
exit 0
