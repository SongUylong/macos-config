"""Lumen tab bar for kitty: pixel "chips" with an icon for what runs in each tab.

  active tab    gold chip, ink text
  other tabs    panel chip, lavender text; a cyan dot when there is new output,
                a pink bell when the tab rang
  right side    ZOOM when one pane is zoomed, and the pane count when a tab is split

Used by `tab_bar_style custom` (lumen.conf). Everything is drawn only when kitty redraws
the tab bar (tab switch, title change), so it costs nothing while idle.
"""
from kitty.boss import get_boss
from kitty.fast_data_types import Screen
from kitty.tab_bar import DrawData, ExtraData, TabBarData, as_rgb

INK, BAR, PANEL, PANEL_L = 0x0D0821, 0x0D0821, 0x21183F, 0x2D2257
GOLD, LAV, DIM, TEXT = 0xFFC857, 0xB9A6FF, 0x6B5AA8, 0xF4EFFF
CYAN, PINK, GREEN = 0x5EE6FF, 0xFF7AC6, 0x7CF29A

# foreground program -> Nerd Font icon
ICONS = {
    "nvim": "", "vim": "", "claude": "\U000f06a9", "codex": "\U000f06a9",
    "ssh": "\U000f08c0", "git": "", "lazygit": "", "gh": "",
    "node": "", "npm": "", "pnpm": "", "bun": "", "deno": "",
    "python": "", "python3": "", "uv": "", "swift": "", "cargo": "",
    "docker": "", "btop": "", "htop": "", "yazi": "", "lf": "",
    "tmux": "", "man": "", "less": "", "brew": "", "make": "",
    "zsh": "", "bash": "", "fish": "",
}
SHELL = ""


def _icon(tab: TabBarData) -> str:
    try:
        t = get_boss().tab_for_id(tab.tab_id)
        w = t.active_window if t else None
        procs = w.child.foreground_processes if w else []
        for p in procs:
            cmd = p.get("cmdline") or []
            if not cmd:
                continue
            name = cmd[0].rsplit("/", 1)[-1].lstrip("-")
            if name in ("node", "bun") and len(cmd) > 1 and "claude" in cmd[1]:
                name = "claude"
            if name in ICONS and ICONS[name] != SHELL:
                return ICONS[name]
    except Exception:
        pass
    return SHELL


def _put(screen: Screen, text: str, fg: int, bg: int, bold: bool = False) -> None:
    screen.cursor.fg, screen.cursor.bg, screen.cursor.bold = as_rgb(fg), as_rgb(bg), bold
    screen.draw(text)


def draw_tab(draw_data: DrawData, screen: Screen, tab: TabBarData, before: int,
             max_title_length: int, index: int, is_last: bool, extra_data: ExtraData) -> int:
    active = tab.is_active
    bg = GOLD if active else PANEL_L
    fg = INK if active else LAV
    room = max(6, min(26, max_title_length - 9))
    title = tab.title.strip() or "kitty"
    if len(title) > room:
        title = title[: room - 1] + "…"

    if before == 0:
        _put(screen, " ", TEXT, BAR)
    _put(screen, "▐", bg, BAR)                                  # hard pixel edge
    _put(screen, f"{index}", INK if active else GOLD, bg, bold=True)
    _put(screen, f" {_icon(tab)} ", fg, bg)
    _put(screen, title, fg, bg, bold=active)
    if not active and tab.needs_attention:
        _put(screen, " ", PINK, bg)
    elif not active and tab.has_activity_since_last_focus:
        _put(screen, " ●", CYAN, bg)
    _put(screen, " ", fg, bg)
    _put(screen, "▌", bg, BAR)
    _put(screen, " ", TEXT, BAR)
    end = screen.cursor.x

    if is_last:
        try:
            cur = get_boss().active_tab
            n = len(cur.windows) if cur else 1
            zoom = bool(cur and cur.current_layout.name == "stack" and n > 1)
        except Exception:
            n, zoom = 1, False
        parts = []
        if zoom:
            parts.append(("  ZOOM ", INK, GOLD))
        if n > 1:
            parts.append((f"  {n} ", LAV, PANEL))
        width = sum(len(p[0]) for p in parts) + 1
        if parts and screen.columns > end + width:
            _put(screen, " " * (screen.columns - end - width), TEXT, BAR)
            for text, f, b in parts:
                _put(screen, text, f, b, bold=True)
            _put(screen, " ", TEXT, BAR)
            screen.cursor.x = end
    screen.cursor.bold = False
    return end
