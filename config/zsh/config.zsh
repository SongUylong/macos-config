# ──────────────────────────────────────────────────────────────────────────────
# Shared ZSH config — macOS
# ──────────────────────────────────────────────────────────────────────────────
# ──────────────────────────────────────────────────────────────────────────────

# ── PATH ──────────────────────────────────────────────────────────────────────
export LANG="en_US.UTF-8"
export LC_ALL="en_US.UTF-8"
export LC_CTYPE="en_US.UTF-8"
setopt COMBINING_CHARS

export PATH="/opt/homebrew/bin:$PATH"
export PATH="$HOME/.local/bin:$PATH"
export PATH="$HOME/bin:$PATH"
export PATH="$PATH:$HOME/.config/composer/vendor/bin"
export PATH="$PATH:$HOME/.composer/vendor/bin"
export PATH="$PATH:$HOME/.spicetify"
export PATH="$HOME/miniconda3/condabin:$PATH"
export PATH="$HOME/.antigravity/antigravity/bin:$PATH"

# ── Zinit ─────────────────────────────────────────────────────────────────────
ZINIT_HOME="${XDG_DATA_HOME:-${HOME}/.local/share}/zinit/zinit.git"
if [[ ! -f "$ZINIT_HOME/zinit.zsh" ]]; then
  command mkdir -p "${ZINIT_HOME%/*}" && command chmod g-rwX "${ZINIT_HOME%/*}"
  command git clone https://github.com/zdharma-continuum/zinit "$ZINIT_HOME"
fi
source "$ZINIT_HOME/zinit.zsh"
autoload -Uz _zinit
(( ${+_comps} )) && _comps[zinit]=_zinit

# ── Plugins ───────────────────────────────────────────────────────────────────
zinit ice depth=1; zinit light romkatv/powerlevel10k
zinit light zsh-users/zsh-syntax-highlighting
zinit light zsh-users/zsh-completions
zinit light zsh-users/zsh-autosuggestions
zinit light Aloxaf/fzf-tab
zinit light hlissner/zsh-autopair

zinit snippet OMZP::git
zinit snippet OMZP::command-not-found
zinit snippet OMZP::docker
zinit snippet OMZP::npm

fpath=($HOME/.docker/completions $fpath)
autoload -Uz compinit
# Cache compinit for speed (full check only once every 24h)
if [[ -n ${ZDOTDIR:-$HOME}/.zcompdump(#qN.mh+24) ]]; then
  compinit
else
  compinit -C
fi
zinit cdreplay -q

# ── Prompt ────────────────────────────────────────────────────────────────────
[[ -f ~/.p10k.zsh ]] && source ~/.p10k.zsh

# ── History ───────────────────────────────────────────────────────────────────
HISTSIZE=5000
SAVEHIST=5000
HISTFILE=~/.zsh_history
HISTDUP=erase
setopt appendhistory sharehistory hist_ignore_space hist_ignore_all_dups \
       hist_save_no_dups hist_find_no_dups hist_ignore_dups histignorealldups

# ── Completion ────────────────────────────────────────────────────────────────
setopt nocaseglob nocasematch
zstyle ':completion:*' matcher-list 'm:{a-z}={A-Za-z}'
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' menu no
zstyle ':fzf-tab:complete:cd:*' fzf-preview 'ls --color $realpath'
zstyle ':fzf-tab:complete:__zoxide_z:*' fzf-preview 'ls --color $realpath'

# ── Key bindings ──────────────────────────────────────────────────────────────
bindkey '^p' history-beginning-search-backward
bindkey '^n' history-beginning-search-forward
unset ZVM_READKEY_ENGINE
bindkey -e

# ── FZF ───────────────────────────────────────────────────────────────────────
[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh
eval "$(fzf --zsh)"
export FZF_CTRL_T_OPTS="
  --walker-skip .git,node_modules,target
  --preview 'bat -n --color=always {}'
  --bind 'ctrl-/:change-preview-window(down|hidden|)'"
export FZF_CTRL_R_OPTS="
  --bind 'ctrl-y:execute-silent(echo -n {2..} | pbcopy)+abort'
  --color header:italic
  --header 'Press CTRL-Y to copy command into clipboard'"
export FZF_ALT_C_OPTS="
  --walker-skip .git,node_modules,target
  --preview 'tree -C {}'"

# ── Zoxide ────────────────────────────────────────────────────────────────────
eval "$(zoxide init --cmd cd zsh)"

# ── Aliases ───────────────────────────────────────────────────────────────────
alias c='clear'
alias music='rmpc'
alias nvimd="sudo -E nvim"
alias ls='eza -F --group-directories-first --sort=extension'
alias ll='eza -la --header --group-directories-first --sort=extension'
alias la='eza -a --group-directories-first --sort=extension'
alias ld='eza -d */'
alias lsize='eza -l --sort=size --group-directories-first'
alias ldate='eza -l --sort=modified --group-directories-first'
alias lgit='eza -l --git --group-directories-first'
alias lt='tree -a'
alias nvid='neovide & disown && exit'
alias mux='tmuxinator'
alias cursor='open -a Cursor'
function cmux() {
  if [[ $# -eq 0 ]]; then
    open -a cmux
  elif [[ "$1" == "." ]]; then
    open -a cmux --args --cwd "$PWD"
  elif [[ -d "$1" ]]; then
    open -a cmux --args --cwd "$(cd "$1" && pwd)"
  else
    command cmux "$@"
  fi
}
alias webai='open-webui serve --port 1234'

export EDITOR=nvim

# ── SSL / Node ────────────────────────────────────────────────────────────────
export NODE_EXTRA_CA_CERTS=$HOME/.ssl/system-certs.pem

# ── NVM (Lazy Loaded) ─────────────────────────────────────────────────────────
export NVM_DIR="$HOME/.nvm"

_lazy_load_nvm() {
  if [[ -z "$NVM_LAZY_LOADED" ]]; then
    export NVM_LAZY_LOADED=1
    # Unset the placeholder functions. Silencing errors to avoid "no such hash table element".
    unset -f nvm node npm npx 2>/dev/null
    [ -s "$NVM_DIR/nvm.sh" ]           && source "$NVM_DIR/nvm.sh"
    [ -s "$NVM_DIR/bash_completion" ]  && source "$NVM_DIR/bash_completion"
  fi
}

# Create placeholder functions that trigger the lazy load.
# NB: unfunction the placeholders FIRST so the wrapper can never re-enter
# itself; guard the loader call so a missing _lazy_load_nvm (e.g. in a
# non-interactive shell) is skipped instead of hitting command_not_found and
# recursing until FUNCNEST. node/npm/npx then resolve to the real PATH binary.
for cmd in nvm node npm npx; do
  eval "${cmd}() {
    unfunction nvm node npm npx 2>/dev/null
    typeset -f _lazy_load_nvm >/dev/null && _lazy_load_nvm
    ${cmd} \"\$@\"
  }"
done

# Auto-switch node version from .nvmrc
autoload -U add-zsh-hook
load-nvmrc() {
  # Only attempt to load and switch if nvm.sh exists
  [ -s "$NVM_DIR/nvm.sh" ] || return

  # Check if we should even bother (e.g. .nvmrc exists in hierarchy)
  # nvm_find_nvmrc is only available after loading, so we do a quick check
  if [[ -f .nvmrc || -f .node-version ]] || [[ -n "$NVM_LAZY_LOADED" ]]; then
    _lazy_load_nvm
    
    local node_version="$(nvm version)"
    local nvmrc_path="$(nvm_find_nvmrc)"
    
    if [ -n "$nvmrc_path" ]; then
      local nvmrc_node_version=$(nvm version "$(cat "${nvmrc_path}")")
      if [ "$nvmrc_node_version" = "N/A" ]; then
        nvm install
      elif [ "$nvmrc_node_version" != "$node_version" ]; then
        nvm use
      fi
    elif [[ "$node_version" != "$(nvm version default)" && -n "$NVM_LAZY_LOADED" ]]; then
      # If we were on a custom version and left a dir with .nvmrc, go back to default
      nvm use default 2>/dev/null
    fi
  fi
}
add-zsh-hook chpwd load-nvmrc
# REMOVED: startup `load-nvmrc` call to keep launch instant

# ── TheFuck (Lazy Loaded) ─────────────────────────────────────────────────────
fk() {
  unset -f fk
  eval $(thefuck --alias fk)
  fk "$@"
}

# ── Pyenv ─────────────────────────────────────────────────────────────────────
export PYENV_ROOT="$HOME/.pyenv"
[[ -d $PYENV_ROOT/bin ]] && export PATH="$PYENV_ROOT/bin:$PATH"
eval "$(pyenv init --no-rehash -)"

# ── Yazi helper ───────────────────────────────────────────────────────────────
function y() {
  local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd
  yazi "$@" --cwd-file="$tmp"
  if cwd="$(command cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
    builtin cd -- "$cwd"
  fi
  rm -f -- "$tmp"
}

# ── Lumen colours for fzf, eza, bat, delta, highlighting; atuin on Ctrl+R ──────
[[ -f "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/lumen.zsh" ]] && source "${XDG_CONFIG_HOME:-$HOME/.config}/zsh/lumen.zsh"
