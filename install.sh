#!/usr/bin/env bash
# ==============================================================================
#  install.sh — symlink dotfiles to ~/.config + editor apps (Cursor, VS Code, Antigravity)
# ==============================================================================
# Editor config: all sources under ~/dotfiles/editors/
#   settings.shared.json, keybindings.json, extensions.txt, overrides/*.json
# Optional: INSTALL_EDITOR_EXTENSIONS=1  — also install extensions from extensions.txt
# Optional: SKIP_SYNC_EDITORS=1          — skip Cursor/VS Code/Antigravity linking
# ==============================================================================
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$HOME/.config"

RESET="\033[0m"
BOLD="\033[1m"
GREEN="\033[0;32m"
BLUE="\033[0;34m"
YELLOW="\033[0;33m"

ok()   { echo -e "${BOLD}${GREEN} ✔ ${RESET} $*"; }
info() { echo -e "${BOLD}${BLUE} ➜ ${RESET} $*"; }
warn() { echo -e "${BOLD}${YELLOW} ⚠ ${RESET} $*"; }

link() {
  local src="$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ -e "$dst" && ! -L "$dst" ]]; then
    warn "$dst exists and is not a symlink — backing up to ${dst}.bak"
    mv "$dst" "${dst}.bak"
  fi
  ln -sfn "$src" "$dst"
  ok "$(basename "$dst")"
}

echo -e "\n${BOLD} Linking dotfiles → ~/.config${RESET}\n"

mkdir -p "$CONFIG"

# ── ~/.config/* ───────────────────────────────────────────────────────────────
for dir in \
  nvim opencode tmux tmuxinator \
  wezterm yazi zellij \
  yabai skhd borders fastfetch neovide sketchybar; do
  link "$DOTFILES/config/$dir" "$CONFIG/$dir"
done

# ── kitty / ghostty (per-file links; Lumen theme) ────────────────────────────
for f in kitty.conf lumen.conf theme.conf tab_bar.py smart_paste.py; do
  link "$DOTFILES/config/kitty/$f" "$CONFIG/kitty/$f"
done
link "$DOTFILES/config/ghostty/config" "$CONFIG/ghostty/config"

# ── Fonts (Pixelify Sans + Silkscreen: NotchDock's Lumen top bar and dock) ───
mkdir -p "$HOME/Library/Fonts"
for f in "$DOTFILES"/fonts/*.ttf; do
  [[ -e "$f" ]] || continue
  cmp -s "$f" "$HOME/Library/Fonts/$(basename "$f")" || cp "$f" "$HOME/Library/Fonts/"
done
ok "fonts"

# ── Claude Code status line (Lumen colours) ──────────────────────────────────
link "$DOTFILES/config/claude/statusline-command.sh" "$HOME/.claude/statusline-command.sh"
mkdir -p "$HOME/.local/bin" && link "$DOTFILES/config/claude/claude-switch" "$HOME/.local/bin/claude-switch"
if command -v jq >/dev/null && [[ -f "$HOME/.claude/settings.json" ]] \
   && [[ "$(jq -r '.statusLine.command // empty' "$HOME/.claude/settings.json")" != "bash ~/.claude/statusline-command.sh" ]]; then
  tmp="$(mktemp)"
  jq '.statusLine={"type":"command","command":"bash ~/.claude/statusline-command.sh"}' "$HOME/.claude/settings.json" > "$tmp" \
    && cat "$tmp" > "$HOME/.claude/settings.json"
  rm -f "$tmp"
  ok "claude statusLine"
fi

# ── zsh ───────────────────────────────────────────────────────────────────────
mkdir -p "$CONFIG/zsh"
link "$DOTFILES/config/zsh/config.zsh" "$CONFIG/zsh/config.zsh"
link "$DOTFILES/config/zsh/.zshrc"     "$HOME/.zshrc"

# ── yabai / skhd (also read from HOME) ───────────────────────────────────────
link "$DOTFILES/config/yabai/yabairc" "$HOME/.yabairc"
link "$DOTFILES/config/skhd/skhdrc" "$HOME/.skhdrc"

if [[ -L "$HOME/.aerospace.toml" ]]; then
  rm "$HOME/.aerospace.toml"
  warn "Removed ~/.aerospace.toml symlink; yabai is now the active WM config"
fi

# ── Cursor / VS Code / Antigravity (sources: ~/dotfiles/editors/) ─────────────
if [[ -x "$DOTFILES/scripts/sync-editors" && "${SKIP_SYNC_EDITORS:-0}" != "1" ]]; then
  echo -e "\n${BOLD} Editor apps (Cursor, VS Code, Antigravity) ${RESET}\n"
  SYNC_ARGS=()
  if [[ "${INSTALL_EDITOR_EXTENSIONS:-0}" == "1" ]]; then
    SYNC_ARGS+=(--install-extensions)
  fi
  if ((${#SYNC_ARGS[@]} > 0)); then
    "$DOTFILES/scripts/sync-editors" "${SYNC_ARGS[@]}"
  else
    "$DOTFILES/scripts/sync-editors"
  fi
fi

echo -e "\n${BOLD}${GREEN} Done!${RESET} Run ${BOLD}exec zsh${RESET} to reload your shell.\n"
