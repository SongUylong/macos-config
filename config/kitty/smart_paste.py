"""Lumen: Cmd+V in kitty.

Text on the clipboard: normal kitty paste.
Only an image on the clipboard (a screenshot, a copied picture): press Ctrl+V
in the program instead, which is how Claude Code and similar TUIs read images
from the clipboard. Ported from the Fedora config (wl-paste -> NSPasteboard
types via osascript's `clipboard info`).

Debug: what it decided is appended to ~/.cache/kitty-smart-paste.log.
"""
import os
import subprocess
import time

from kittens.tui.handler import result_handler

LOG = os.path.expanduser("~/.cache/kitty-smart-paste.log")


def log(msg):
    try:
        with open(LOG, "a") as f:
            f.write(time.strftime("%H:%M:%S ") + msg + "\n")
    except Exception:
        pass


def main(args):
    pass


def clipboard_info():
    try:
        return subprocess.run(["/usr/bin/osascript", "-e", "clipboard info"],
                              capture_output=True, text=True, timeout=2).stdout
    except Exception as e:
        log(f"clipboard info failed: {e}")
        return ""


@result_handler(no_ui=True)
def handle_result(args, answer, target_window_id, boss):
    w = boss.window_id_map.get(target_window_id)
    if w is None:
        log("no window")
        return
    info = clipboard_info()
    has_image = any(t in info for t in ("PNGf", "TIFF", "JPEG", "GIFf"))
    has_text = any(t in info for t in ("utf8", "string", "Unicode text", "ut16"))
    if has_image and not has_text:
        # Send a real Ctrl+V key press, encoded for whatever keyboard mode the program
        # asked for (Claude Code uses kitty's extended keyboard protocol, where a raw
        # 0x16 byte is not read as Ctrl+V).
        try:
            boss.call_remote_control(w, ("send-key", f"--match=id:{w.id}", "ctrl+v"))
            log("image -> ctrl+v (send-key)")
        except Exception as e:
            w.write_to_child(b"\x16")
            log(f"image -> ctrl+v (raw byte, send-key failed: {e})")
    else:
        log(f"text paste (image={has_image} text={has_text})")
        boss.paste_from_clipboard()
