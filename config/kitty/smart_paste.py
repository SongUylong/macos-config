"""Lumen: Cmd+V in kitty.

Text on the clipboard: normal kitty paste.
Only an image on the clipboard (a screenshot, a copied picture): send Ctrl+V
to the program instead, which is how Claude Code and similar TUIs read images
from the clipboard. Ported from the Fedora config (wl-paste -> NSPasteboard
types via osascript's `clipboard info`).
"""
import subprocess

from kittens.tui.handler import result_handler


def main(args):
    pass


def clipboard_info():
    try:
        return subprocess.run(["/usr/bin/osascript", "-e", "clipboard info"],
                              capture_output=True, text=True, timeout=1).stdout
    except Exception:
        return ""


@result_handler(no_ui=True)
def handle_result(args, answer, target_window_id, boss):
    w = boss.window_id_map.get(target_window_id)
    if w is None:
        return
    info = clipboard_info()
    has_image = any(t in info for t in ("PNGf", "TIFF", "JPEG", "GIFf", "«class PNGf»"))
    has_text = any(t in info for t in ("utf8", "string", "Unicode text", "«class ut16»"))
    if has_image and not has_text:
        w.write_to_child(b"\x16")  # Ctrl+V
    else:
        boss.paste_from_clipboard()
