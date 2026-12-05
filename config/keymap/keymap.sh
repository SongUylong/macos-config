#!/bin/bash
# ~/dotfiles/config/keymap/keymap.sh: key remaps without Karabiner (replaced it on 2026-11-30).
# macOS applies these itself (hidutil), so nothing keeps running. Run at login by
# com.eric.keymap.plist (install.sh installs it). The mapping lasts until logout.
#   Caps Lock          -> Escape
#   fn                 -> Left Control
#   Dictation key (F5) -> F5, which skhd turns into the mic mute toggle (mic-toggle.sh)
/usr/bin/hidutil property --set '{"UserKeyMapping":[
  {"HIDKeyboardModifierMappingSrc":0x700000039,"HIDKeyboardModifierMappingDst":0x700000029},
  {"HIDKeyboardModifierMappingSrc":0xFF00000003,"HIDKeyboardModifierMappingDst":0x7000000E0},
  {"HIDKeyboardModifierMappingSrc":0xC000000CF,"HIDKeyboardModifierMappingDst":0x70000003E}
]}' >/dev/null
