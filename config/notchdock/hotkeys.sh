#!/bin/bash
# ~/dotfiles/config/notchdock/hotkeys.sh
# Turns on the macOS keyboard shortcuts NotchDock and skhd rely on (macOS 27):
#   163      Show Notification Center -> ctrl-opt-cmd-N  (NotchDock's bell sends this)
#   118-123  Switch to Desktop 1-6    -> ctrl-1..6        (skhd alt-1..6 sends these, since
#                                                         yabai can't switch spaces on 27)
set -euo pipefail
P=/usr/libexec/PlistBuddy
PL="$HOME/Library/Preferences/com.apple.symbolichotkeys.plist"
set_key() {  # id ascii keycode modifiers
  local K=":AppleSymbolicHotKeys:$1"
  $P -c "Delete $K" "$PL" 2>/dev/null || true
  $P -c "Add $K dict" -c "Add $K:enabled bool true" -c "Add $K:value dict" \
     -c "Add $K:value:type string standard" -c "Add $K:value:parameters array" \
     -c "Add $K:value:parameters: integer $2" -c "Add $K:value:parameters: integer $3" \
     -c "Add $K:value:parameters: integer $4" "$PL"
}
set_key 163 110 45 1835008            # ctrl+opt+cmd N
i=0
for kc in 18 19 20 21 23 22; do        # key codes for 1..6
  set_key $((118 + i)) $((49 + i)) "$kc" 262144   # ctrl
  i=$((i + 1))
done
killall cfprefsd 2>/dev/null || true
/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u
echo "hotkeys set"
