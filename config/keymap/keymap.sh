#!/bin/bash
# ~/dotfiles/config/keymap/keymap.sh: key remaps without Karabiner (replaced it on 2026-11-30).
# macOS applies these itself (hidutil), so nothing keeps running. Run at login by
# com.eric.keymap.plist (install.sh installs it). The mapping lasts until logout.
#
# Every keyboard:
#   Caps Lock -> Escape
#   fn        -> Left Control
#
# The MacBook's own keyboard only (external keyboards keep their Control and F keys):
#   Left Control (bottom-left corner) -> fn / Globe, which changes the typing language
#       (ABC <-> Khmer; "Press Globe key to: Change Input Source", set below)
#   fn (next to it)                   -> Left Control   (so the two keys are swapped)
#   F3 to F9                          -> nothing        (Mission Control, Spotlight, Dictation,
#       Do Not Disturb, previous, play/pause, next; also the plain F3-F9 you get with fn held)
#       To get them back, delete the lines marked "top row" and run this script again.
#       F5 used to mute the microphone (skhd, mic-toggle.sh); the MIC tile in the control
#       center still does that.
NONE=0x700000000
BUILTIN='{"Product":"Apple Internal Keyboard / Trackpad","PrimaryUsagePage":1,"PrimaryUsage":6}'

m() { printf '{"HIDKeyboardModifierMappingSrc":%s,"HIDKeyboardModifierMappingDst":%s}' "$1" "$2"; }

/usr/bin/hidutil property --set '{"UserKeyMapping":['"$(m 0x700000039 0x700000029),$(m 0xFF00000003 0x7000000E0)"']}' >/dev/null

top=""
for src in 0xFF0100000010 0xC00000221 0xC000000CF 0x10000009B 0xC000000B4 0xC000000CD 0xC000000B3 \
           0x70000003C 0x70000003D 0x70000003E 0x70000003F 0x700000040 0x700000041 0x700000042; do   # top row
  top="$top,$(m $src $NONE)"                                                                          # top row
done                                                                                                  # top row
/usr/bin/hidutil property --matching "$BUILTIN" --set '{"UserKeyMapping":['"$(m 0x700000039 0x700000029),$(m 0xFF00000003 0x7000000E0),$(m 0x7000000E0 0xFF00000003)$top"']}' >/dev/null

# The Globe key changes the input source (1), instead of opening the emoji picker.
/usr/bin/defaults write com.apple.HIToolbox AppleFnUsageType -int 1
