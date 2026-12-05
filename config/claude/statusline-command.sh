#!/usr/bin/env bash
# Lumen status line for Claude Code: purple ink, gold, lavender (same palette
# as the top bar). Shows folder, git branch, model, context use and limits.
input=$(cat)
j() { echo "$input" | jq -r "$1 // empty"; }

cwd=$(j '.workspace.current_dir // .cwd'); model=$(j '.model.display_name')
used=$(j '.context_window.used_percentage')
five=$(j '.rate_limits.five_hour.used_percentage'); five_reset=$(j '.rate_limits.five_hour.resets_at')
week=$(j '.rate_limits.seven_day.used_percentage'); week_reset=$(j '.rate_limits.seven_day.resets_at')

c() { printf '\033[38;2;%sm' "$1"; }          # 24-bit foreground
GOLD=$(c "255;200;87"); LAV=$(c "185;166;255"); TXT=$(c "244;239;255"); DIM=$(c "107;90;168")
GREEN=$(c "124;242;154"); PINK=$(c "255;122;198"); RED=$(c "255;93;115"); CYAN=$(c "94;230;255")
B=$'\033[1m'; R=$'\033[0m'; SEP=" ${DIM}│${R} "

# 8-segment pixel meter, colour by level
meter() {
  local p=${1%.*} n i s="" col
  n=$(( (p + 6) / 12 )); [ $n -gt 8 ] && n=8
  if [ "$p" -ge 80 ]; then col=$RED; elif [ "$p" -ge 50 ]; then col=$GOLD; else col=$GREEN; fi
  for i in 1 2 3 4 5 6 7 8; do [ $i -le $n ] && s="$s${col}▰" || s="$s${DIM}▱"; done
  printf '%s%s' "$s" "$R"
}

dir="$cwd"; case "$dir" in "$HOME"*) dir="~${dir#$HOME}" ;; esac
branch=""
if [ -n "$cwd" ] && git -C "$cwd" --no-optional-locks rev-parse --git-dir >/dev/null 2>&1; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
    || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
fi

out="${GOLD}◆${R} ${B}${TXT}${dir}${R}"
[ -n "$branch" ] && out="$out ${PINK} ${branch}${R}"
[ -n "$model" ] && out="$out${SEP}${B}${GOLD}${model}${R}"
[ -n "$used" ] && out="$out${SEP}${LAV}ctx${R} $(meter "$used") ${TXT}$(printf '%.0f%%' "$used")${R}"
lim=""
if [ -n "$five" ]; then
  lim="${LAV}5h${R} ${TXT}$(printf '%.0f%%' "$five")${R}"
  [ -n "$five_reset" ] && lim="$lim ${DIM}$(date -r "$five_reset" +%H:%M 2>/dev/null)${R}"
fi
if [ -n "$week" ]; then
  w="${LAV}7d${R} ${TXT}$(printf '%.0f%%' "$week")${R}"
  [ -n "$week_reset" ] && w="$w ${DIM}$(date -r "$week_reset" '+%a %H:%M' 2>/dev/null)${R}"
  lim="${lim:+$lim ${DIM}·${R} }$w"
fi
[ -n "$lim" ] && out="$out${SEP}$lim"
printf '%s\n' "$out"
