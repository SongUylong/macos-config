# Lumen colours for the terminal tools (sourced from config.zsh). Palette: ink #0d0821,
# panel #21183f, violet #6b4fd8, lavender #b9a6ff, gold #ffc857, pink #ff7ac6, cyan #5ee6ff.

# fzf (also used by fzf-tab, Ctrl+T, Alt+C)
export FZF_DEFAULT_OPTS="--height=60% --layout=reverse --border=sharp --info=inline-right \
--prompt='❯ ' --pointer='▌' --marker='■' --separator='─' --scrollbar='▐' \
--color=bg:-1,bg+:#2d2257,fg:#cbbfff,fg+:#f4efff,hl:#ffc857,hl+:#ffc857 \
--color=border:#6b4fd8,header:#5ee6ff,info:#8a7cc4,prompt:#ffc857,pointer:#ffc857 \
--color=marker:#7cf29a,spinner:#ff7ac6,gutter:-1,separator:#3a2d6e,scrollbar:#6b4fd8,label:#b9a6ff"

# eza: folders lavender, executables green, links cyan, dates and sizes dimmed
export EZA_COLORS="di=1;38;2;185;166;255:ex=38;2;124;242;154:ln=38;2;94;230;255:fi=38;2;244;239;255:\
da=38;2;138;124;196:sn=38;2;255;200;87:sb=38;2;138;124;196:uu=38;2;203;191;255:gu=38;2;138;124;196:\
ur=38;2;255;200;87:uw=38;2;255;122;198:ux=38;2;124;242;154:gr=38;2;138;124;196:gw=38;2;138;124;196:gx=38;2;138;124;196:\
tr=38;2;138;124;196:tw=38;2;138;124;196:tx=38;2;138;124;196:ga=38;2;124;242;154:gm=38;2;255;200;87:gd=38;2;255;93;115:\
hd=1;38;2;255;200;87:xx=38;2;58;45;110"
export LS_COLORS="di=1;38;2;185;166;255:ex=38;2;124;242;154:ln=38;2;94;230;255"

# bat and delta take their colours from kitty's palette, so they are Lumen automatically
export BAT_THEME="ansi"
export BAT_STYLE="numbers,changes,header"
export MANPAGER="sh -c 'col -bx | bat -l man -p'"
export MANROFFOPT="-c"

# typed-ahead suggestion and command colouring
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=#6b5aa8"
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
typeset -gA ZSH_HIGHLIGHT_STYLES
ZSH_HIGHLIGHT_STYLES[command]='fg=#7cf29a,bold'
ZSH_HIGHLIGHT_STYLES[builtin]='fg=#7cf29a'
ZSH_HIGHLIGHT_STYLES[alias]='fg=#7cf29a'
ZSH_HIGHLIGHT_STYLES[function]='fg=#5ee6ff'
ZSH_HIGHLIGHT_STYLES[unknown-token]='fg=#ff5d73,bold'
ZSH_HIGHLIGHT_STYLES[path]='fg=#b9a6ff,underline'
ZSH_HIGHLIGHT_STYLES[single-quoted-argument]='fg=#ffc857'
ZSH_HIGHLIGHT_STYLES[double-quoted-argument]='fg=#ffc857'
ZSH_HIGHLIGHT_STYLES[single-hyphen-option]='fg=#ff7ac6'
ZSH_HIGHLIGHT_STYLES[double-hyphen-option]='fg=#ff7ac6'
ZSH_HIGHLIGHT_STYLES[comment]='fg=#6b5aa8'

# fzf-tab: previews with eza / bat
zstyle ':fzf-tab:*' fzf-flags --height=60% --border=sharp
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'eza -1 --color=always --icons --group-directories-first $realpath'
zstyle ':fzf-tab:complete:__zoxide_z:*' fzf-preview 'eza -1 --color=always --icons --group-directories-first $realpath'
zstyle ':fzf-tab:complete:(nvim|vim|bat|cat|less):*' fzf-preview 'bat -n --color=always --line-range=:200 $realpath 2>/dev/null || eza -1 --color=always $realpath'

alias cat='bat -pp'
alias top='btop'
alias lg='lazygit'

# atuin: Ctrl+R opens the full history search (local only; Up arrow stays as it was)
command -v atuin >/dev/null && eval "$(atuin init zsh --disable-up-arrow)"

# ── Servers ───────────────────────────────────────────────────────────────────
# Servers do not know kitty's terminal type ("xterm-kitty"), which breaks Backspace, vim,
# nano, htop, clear and sudo editors there. Inside kitty, plain `ssh` (and scp-style tools
# that call it) now announce the universal "xterm-256color" instead, so every editor works
# on any server with nothing installed.
#   ssh host        works everywhere (use this)
#   kssh host       kitty's own SSH: copies kitty's terminal definition and shell
#                   integration to the server for the extras (undercurl, images, edit-in-kitty)
if [[ "$TERM" == xterm-kitty ]]; then
  ssh()  { TERM=xterm-256color command ssh "$@"; }
  mosh() { TERM=xterm-256color command mosh "$@"; }
  alias kssh='kitten ssh'
  # edit a file that lives on a server in your local Neovim:  redit host:/etc/nginx/nginx.conf
  redit() { nvim "scp://${1%%:*}/${1#*:}"; }
fi
