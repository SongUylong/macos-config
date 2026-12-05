#!/usr/bin/env python3
"""Lumen theme for Telegram Desktop.

Starts from Telegram's own Night palette (so every one of its ~470 colours is
defined), shifts the blue-grey neutrals to Lumen's purple ink and the blue
accents to violet/lavender, sets a few keys to gold, and adds a tiled pixel
night-sky chat background.

    python3 make-theme.py NIGHT.tdesktop-theme OUT.tdesktop-theme
"""
import colorsys
import io
import random
import re
import sys
import zipfile

from PIL import Image

INK, BG, PANEL, PANEL_L = "#0d0821", "#140d2b", "#21183f", "#2d2257"
VIOLET, LAV, GOLD, TEXT = "#6b4fd8", "#b9a6ff", "#ffc857", "#f4efff"

# Explicit Lumen choices; everything else is recoloured from Night.
OVERRIDES = {
    "windowBg": "#1a1236", "windowBgOver": "#251a4a", "windowBgRipple": "#2d2257",
    "windowFg": TEXT, "windowSubTextFg": "#9d8fd6", "windowBoldFg": TEXT,
    "windowBgActive": VIOLET, "windowFgActive": "#ffffff",
    "activeButtonBg": VIOLET, "activeButtonBgOver": "#7a5fe6", "activeButtonFg": "#ffffff",
    "activeLineFg": GOLD, "activeLineFgError": "#ff5d73",
    "lightButtonFg": LAV, "windowActiveTextFg": LAV,
    "dialogsBg": "#160f2e", "dialogsBgOver": "#221848",
    "dialogsBgActive": VIOLET, "dialogsNameFg": TEXT, "dialogsTextFg": "#9d8fd6",
    "dialogsUnreadBg": GOLD, "dialogsUnreadFg": INK, "dialogsUnreadBgMuted": "#4a3d80",
    "dialogsSentIconFg": GOLD, "dialogsDateFg": "#8a7cc4",
    "msgInBg": PANEL, "msgInBgSelected": "#3a2d6e", "msgInShadow": "#0d082180",
    "msgOutBg": "#3d2a85", "msgOutBgSelected": "#5038a8", "msgOutShadow": "#0d082180",
    "historyLinkInFg": "#5ee6ff", "historyLinkOutFg": "#a6f0ff",
    "historyOutIconFg": GOLD, "historySendingOutIconFg": "#b9a6ffaa",
    "historyComposeAreaBg": "#1a1236", "historyComposeAreaFg": TEXT,
    "historyComposeButtonBg": "#1a1236", "historySendIconFg": GOLD,
    "titleBg": "#160f2e", "titleBgActive": "#160f2e",
    "sideBarBg": "#120b28", "sideBarBgActive": "#2d2257", "sideBarTextFgActive": GOLD,
    "sideBarIconFgActive": GOLD, "sideBarBadgeBg": GOLD, "sideBarBadgeFg": INK,
    "scrollBg": "#ffffff00", "scrollBarBg": "#b9a6ff40", "scrollBarBgOver": "#b9a6ff70",
    "checkboxFg": "#6b5aa8", "radialFg": GOLD, "toastBg": "#0d0821e6",
    # --- readability pass (macOS port, 2026-12-05): the recoloured Night values left
    # secondary text, times and sender names too dark against the purple panels. ---
    "windowSubTextFg": "#b5a8e8", "dialogsTextFg": "#b5a8e8", "dialogsDateFg": "#a093d6",
    "dialogsTextFgService": LAV, "dialogsDraftFg": "#ff7ac6", "dialogsVerifiedIconBg": LAV,
    "msgInBg": "#2a2052", "msgInBgSelected": "#3d2f78",
    "msgInDateFg": "#a99be0", "msgOutDateFg": "#cfc4ff",
    "msgInServiceFg": LAV, "msgOutServiceFg": "#e9e2ff",
    "msgInReplyBarColor": LAV, "msgOutReplyBarColor": GOLD, "msgFileInBg": VIOLET,
    "msgServiceBg": "#2d2257e0",
    "placeholderFg": "#8a7cc4", "placeholderFgActive": "#6b5aa8",
    "menuIconFg": "#a093d6", "menuIconFgOver": TEXT,
    "titleFg": "#8a7cc4", "titleFgActive": "#cbbfff",
    "sideBarTextFg": "#a093d6", "sideBarIconFg": "#a093d6",
    "historyUnreadBarBg": "#2d2257", "historyUnreadBarFg": GOLD,
    # --- v2 (2026-12-05): bolder bubbles, gold active chat, Lumen name colours ---
    "msgOutBg": "#5a3fd0",
    "msgOutBgSelected": "#6d53e0",
    "msgOutDateFg": "#e3dbff",
    "msgOutServiceFg": "#fff1b8",
    "historyTextOutFg": "#ffffff",
    "historyTextInFg": "#f4efff",
    "historyOutIconFg": "#ffc857",
    "historyOutIconFgSelected": "#ffc857",
    "msgInBg": "#2d2257",
    "msgInBgSelected": "#40327c",
    "dialogsBg": "#110a26",
    "dialogsBgOver": "#1d1440",
    "dialogsBgActive": "#3a2d6e",
    "dialogsNameFgActive": "#ffc857",
    "dialogsTextFgActive": "#f4efff",
    "dialogsDateFgActive": "#cbbfff",
    "dialogsTextFgServiceActive": "#fff1b8",
    "dialogsUnreadBgActive": "#ffc857",
    "dialogsUnreadFgActive": "#0d0821",
    "dialogsUnreadBgMuted": "#5a4a94",
    "dialogsSentIconFgActive": "#ffc857",
    "dialogsChatIconFgActive": "#ffc857",
    "historyPeer1NameFg": "#ff7ac6",
    "historyPeer2NameFg": "#7cf29a",
    "historyPeer3NameFg": "#ffc857",
    "historyPeer4NameFg": "#5ee6ff",
    "historyPeer5NameFg": "#b9a6ff",
    "historyPeer6NameFg": "#ff9f6b",
    "historyPeer7NameFg": "#8be9fd",
    "historyPeer8NameFg": "#ffe08f",
    "historyPeer1UserpicBg": "#d6589f",
    "historyPeer2UserpicBg": "#3fb568",
    "historyPeer3UserpicBg": "#c98a2b",
    "historyPeer4UserpicBg": "#2aa6c2",
    "historyPeer5UserpicBg": "#6b4fd8",
    "historyPeer6UserpicBg": "#d9703a",
    "historyPeer7UserpicBg": "#3d8fb0",
    "historyPeer8UserpicBg": "#8a6fd8",
    "topBarBg": "#160f2e",
    "windowBg": "#170f31",
    "historyComposeAreaBg": "#1d1440",
    "historyComposeButtonBg": "#1d1440",
    "filterInputInactiveBg": "#231a47",
    "filterInputActiveBg": "#2d2257",
    "filterInputBorderFg": "#6b4fd8",
    "msgServiceBg": "#3a2d6ee6",
    "msgServiceFg": "#fff1b8",
    "msgServiceBgSelected": "#5038a8",
    "sideBarBg": "#0d0821",
    "menuBg": "#21183f",
    "menuBgOver": "#2d2257",
    "boxBg": "#21183f",
    "boxTitleFg": "#ffc857",
    "historyToDownBg": "#2d2257",
    "historyToDownFg": "#ffc857",
    "historyReplyIconFg": "#ffc857",
    "historyComposeIconFg": "#a093d6",
    "historyComposeIconFgOver": "#ffc857",
    "windowBgOver": "#251a4a",
    "shadowFg": "#00000030",
    "historyUnreadBarBorder": "#6b4fd8",
    "msgWaveformInActive": "#b9a6ff",
    "msgWaveformOutActive": "#ffc857",
    "msgInMonoFg": "#7cf29a",
    "msgOutMonoFg": "#fff1b8",
    "mediaInFg": "#a99be0",
    "mediaOutFg": "#e3dbff",
    "msgFileOutBg": "#ffc857",
    "historyFileOutIconFg": "#0d0821",
    "historyLinkInFg": "#5ee6ff",
    "historyLinkOutFg": "#fff1b8",
    "dialogsOnlineBadgeFg": "#7cf29a",
}

HEX = re.compile(r"^#([0-9a-fA-F]{6})([0-9a-fA-F]{2})?$")


def recolor(hexval):
    m = HEX.match(hexval)
    if not m:
        return hexval
    rgb, alpha = m.group(1), m.group(2) or ""
    r, g, b = (int(rgb[i:i + 2], 16) / 255 for i in (0, 2, 4))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    hue = h * 360
    if s < 0.33 or (190 <= hue <= 225 and l < 0.3):
        # Night's blue-grey neutrals -> purple-tinted neutrals.
        h = 258 / 360
        s = 0.42 if l < 0.5 else 0.30 if l < 0.8 else 0.55
    elif 185 <= hue <= 235:
        # Blue accents -> violet (dark/mid) or lavender (light).
        h = 255 / 360
        s = min(1.0, s * 1.1 + 0.1)
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return "#%02x%02x%02x%s" % (round(r * 255), round(g * 255), round(b * 255), alpha)


def palette(src):
    out = []
    for line in src.splitlines():
        m = re.match(r"^(\w+):\s*([^;]+);(.*)$", line)
        if not m:
            out.append(line)
            continue
        key, val, rest = m.group(1), m.group(2).strip(), m.group(3)
        if key in OVERRIDES:
            val = OVERRIDES[key]
        elif val.startswith("#"):
            val = recolor(val)
        out.append("%s: %s;%s" % (key, val, rest))
    return "\n".join(out) + "\n"


def sky_tile(size=192, seed=7):
    """Tiled chat background: Lumen night sky with chunky pixel stars."""
    rnd = random.Random(seed)
    im = Image.new("RGB", (size, size), (20, 13, 43))
    px = im.load()
    def dot(x, y, c, n=2):
        for dy in range(n):
            for dx in range(n):
                px[(x + dx) % size, (y + dy) % size] = c
    for _ in range(46):                                   # faint dust
        dot(rnd.randrange(size), rnd.randrange(size), (46, 34, 92))
    for _ in range(12):                                   # stars
        dot(rnd.randrange(size), rnd.randrange(size), rnd.choice([(124, 104, 210), (90, 74, 170)]))
    for _ in range(4):                                    # twinkles
        x, y = rnd.randrange(size), rnd.randrange(size)
        c = rnd.choice([(150, 128, 230), (170, 140, 90)])
        for dx, dy in ((0, 0), (2, 0), (-2, 0), (0, 2), (0, -2)):
            dot(x + dx, y + dy, c)
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


def main(src_theme, out_path):
    with zipfile.ZipFile(src_theme) as z:
        colors = z.read("colors.tdesktop-theme").decode("utf-8")
    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("colors.tdesktop-theme", palette(colors))
        z.writestr("tiled.png", sky_tile())
    print(out_path)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
