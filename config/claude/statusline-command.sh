#!/usr/bin/env bash
# Lumen status line for Claude Code: purple ink, gold, lavender (same palette as the top bar).
#   line 1: folder, git branch and changed files, model, account, session time / lines / cost
#   line 2: context, 5-hour and weekly limits as meters, with the time left until each resets
input=$(cat)
j() { echo "$input" | jq -r "$1 // empty"; }

cwd=$(j '.workspace.current_dir // .cwd'); model=$(j '.model.display_name')
used=$(j '.context_window.used_percentage')
five=$(j '.rate_limits.five_hour.used_percentage'); five_reset=$(j '.rate_limits.five_hour.resets_at')
week=$(j '.rate_limits.seven_day.used_percentage'); week_reset=$(j '.rate_limits.seven_day.resets_at')

# Live feed for NotchDock's AI usage card: Claude Code hands us the exact rate-limit numbers on
# every render, so save them (no API call, never rate-limited). One file per account.
if [ -n "$five" ] || [ -n "$week" ]; then
  acct=personal; case "${CLAUDE_CONFIG_DIR:-}" in *claude-company*) acct=company ;; esac
  live="$HOME/.cache/sketchybar/claude_live_$acct.json"
  new=$(jq -c '{five_hour: {utilization: .rate_limits.five_hour.used_percentage, resets_at: .rate_limits.five_hour.resets_at},
                seven_day: {utilization: .rate_limits.seven_day.used_percentage, resets_at: .rate_limits.seven_day.resets_at}}' <<< "$input" 2>/dev/null)
  if [ -n "$new" ] && [ "$new" != "$(cat "$live" 2>/dev/null)" ]; then
    mkdir -p "${live%/*}" && printf '%s' "$new" > "$live.$$" && mv "$live.$$" "$live"
  elif [ -n "$new" ] && [ -n "$(find "$live" -mmin +2 2>/dev/null)" ]; then
    touch "$live"   # unchanged numbers are still a fresh reading
  fi
fi

c() { printf '\033[38;2;%sm' "$1"; }          # 24-bit foreground
GOLD=$(c "255;200;87"); LAV=$(c "185;166;255"); TXT=$(c "244;239;255"); DIM=$(c "107;90;168")
GREEN=$(c "124;242;154"); PINK=$(c "255;122;198"); RED=$(c "255;93;115"); CYAN=$(c "94;230;255")
B=$'\033[1m'; R=$'\033[0m'; SEP=" ${DIM}│${R} "
NOW=$(date +%s)

# pixel meter, colour by level: meter <pct> [cells]
meter() {
  local p=${1%.*} cells=${2:-8} n i s="" col
  n=$(( (p * cells + 50) / 100 )); [ "$p" -gt 0 ] && [ "$n" -eq 0 ] && n=1; [ "$n" -gt "$cells" ] && n=$cells
  if [ "$p" -ge 80 ]; then col=$RED; elif [ "$p" -ge 50 ]; then col=$GOLD; else col=$GREEN; fi
  for ((i = 1; i <= cells; i++)); do
    if [ "$i" -le "$n" ]; then s="$s${col}▰"; else s="$s${DIM}▱"; fi
  done
  printf '%s%s' "$s" "$R"
}

left() {   # epoch -> "3h07m" / "2d4h" / "12m"
  local d=$(( $1 - NOW ))
  if   [ "$d" -le 0 ];     then printf 'now'
  elif [ "$d" -ge 86400 ]; then printf '%dd%dh' $((d/86400)) $((d%86400/3600))
  elif [ "$d" -ge 3600 ];  then printf '%dh%02dm' $((d/3600)) $((d%3600/60))
  else printf '%dm' $((d/60)); fi
}

# limit <label> <pct> <reset epoch> <window seconds>: meter, percent, time left, and a warning
# mark when usage is running ahead of the clock (it would run out before the reset).
limit() {
  local label=$1 p=${2%.*} reset=$3 win=$4 out pace="" remain elapsed
  out="${LAV}${label}${R} $(meter "$p" 10) ${B}${TXT}${p}%${R}"
  if [ -n "$reset" ]; then
    remain=$(( reset - NOW )); [ "$remain" -lt 0 ] && remain=0
    elapsed=$(( (win - remain) * 100 / win ))
    if [ "$p" -ge 20 ] && [ "$p" -gt $(( elapsed + 15 )) ]; then pace=" ${RED} fast${R}"; fi
    out="$out ${DIM}${R} ${CYAN}$(left "$reset")${R}$pace"
  fi
  printf '%s' "$out"
}

dir="$cwd"; case "$dir" in "$HOME"*) dir="~${dir#"$HOME"}" ;; esac
branch=""; dirty=""
if [ -n "$cwd" ] && git -C "$cwd" --no-optional-locks rev-parse --git-dir >/dev/null 2>&1; then
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null \
    || git -C "$cwd" --no-optional-locks rev-parse --short HEAD 2>/dev/null)
  n=$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  if [ "${n:-0}" -gt 0 ]; then dirty=" ${GOLD}±${n}${R}"; fi
fi

# which account this session runs on (a work address = company)
mail=$(jq -r '.oauthAccount.emailAddress // empty' "${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json" 2>/dev/null)
who=""
case "$mail" in
  "") ;;
  *@gmail.com|*@googlemail.com|*@outlook.com|*@hotmail.com|*@icloud.com|*@me.com|*@yahoo.com|*@proton.me) who="${GREEN} personal${R}" ;;
  *) who="${CYAN} company${R}" ;;
esac
cost=$(j '.cost.total_cost_usd'); dur=$(j '.cost.total_duration_ms')
add=$(j '.cost.total_lines_added'); del=$(j '.cost.total_lines_removed')

# line 1: where you are and what is running
l1="${GOLD} ${R} ${B}${TXT}${dir}${R}"
if [ -n "$branch" ]; then l1="$l1 ${PINK} ${branch}${R}${dirty}"; fi
if [ -n "$model" ]; then
  l1="$l1${SEP}${GOLD}󰚩 ${B}${model}${R}"
  # thinking effort (low / medium / high / max), and a bolt when fast mode is on
  effort=$(j '.effort.level')
  if [ -n "$effort" ]; then
    case "$effort" in low) ec=$DIM ;; medium) ec=$LAV ;; high) ec=$GOLD ;; *) ec=$PINK ;; esac
    l1="$l1 ${ec}󰧑 ${effort}${R}"
  fi
  if [ "$(j '.fast_mode')" = "true" ]; then l1="$l1 ${CYAN}󱐋 fast${R}"; fi
fi
if [ -n "$who" ]; then l1="$l1${SEP}$who"; fi
sess=""
if [ -n "$dur" ]; then
  d=${dur%.*}
  sess="${LAV}${R} ${TXT}$(( d / 3600000 ))h$(printf '%02d' $(( d % 3600000 / 60000 )))m${R}"
fi
if [ "${add:-0}" != 0 ] || [ "${del:-0}" != 0 ]; then
  sess="${sess:+$sess }${GREEN}+${add:-0}${R} ${RED}-${del:-0}${R}"
fi
if [ -n "$cost" ]; then sess="${sess:+$sess }${DIM}\$$(printf '%.2f' "$cost")${R}"; fi
if [ -n "$sess" ]; then l1="$l1${SEP}$sess"; fi

# line 2: the three meters that decide how long you can keep going
l2=""
if [ -n "$used" ]; then l2="${LAV} ctx${R} $(meter "$used" 10) ${B}${TXT}$(printf '%.0f%%' "$used")${R}"; fi
if [ -n "$five" ]; then l2="${l2:+$l2${SEP}}$(limit " 5h" "$five" "$five_reset" 18000)"; fi
if [ -n "$week" ]; then l2="${l2:+$l2${SEP}}$(limit " week" "$week" "$week_reset" 604800)"; fi
printf '%s\n' "$l1"
if [ -n "$l2" ]; then printf '%s\n' "$l2"; fi
