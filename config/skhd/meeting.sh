#!/bin/bash
# Ctrl+Shift+Space: meeting recording mode.
#   first press   a pill appears top right (time + waveform) and records your mic and the call audio
#   click the pill, or press again   stop -> transcribe locally (whisper) -> summarise (Claude)
#                                    -> PDF meeting notes -> sent to your Telegram
#   right-click the pill             stop and throw the recording away
# Everything is kept in ~/Documents/Meetings/<date>/ (audio, transcript, notes.md, notes.pdf).
#
#   meeting.sh                 toggle
#   meeting.sh --process DIR   redo transcript/notes/PDF/send for a folder that has audio
# Settings (env): MEETING_LANG=auto  MEETING_MODEL=sonnet  MEETING_SEND=1  MEETING_DIR=~/Documents/Meetings
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
CACHE="$HOME/.cache/meeting"; mkdir -p "$CACHE"
HUD="$CACHE/meeting-hud"; PIDF="$CACHE/hud.pid"
ROOT="${MEETING_DIR:-$HOME/Documents/Meetings}"
WMODEL="${DICTATE_MODEL:-$HOME/.local/share/whisper/ggml-large-v3-turbo-q5_0.bin}"

note() { osascript -e "display notification \"$1\" with title \"Meeting notes\"" >/dev/null 2>&1; }

# ---- transcript -> notes -> PDF -> Telegram, for one meeting folder ----
process() {
  local dir=$1 hud=${2:-}
  stage() { printf '%s' "$1" > "$dir/stage"; [ -n "$hud" ] && kill -USR2 "$hud" 2>/dev/null; }
  finish() { stage "$1"; sleep "${2:-3}"; [ -n "$hud" ] && kill -TERM "$hud" 2>/dev/null; }

  # 1. one 16 kHz track from the mic and the call audio
  stage "MIXING AUDIO"
  local ins=() n=0 f
  for f in "$dir/mic.m4a" "$dir/sys.m4a"; do
    [ -s "$f" ] && ffprobe -v error -show_entries format=duration -of csv=p=0 "$f" >/dev/null 2>&1 && { ins+=(-i "$f"); n=$((n+1)); }
  done
  if [ $n -eq 0 ]; then finish "NO AUDIO RECORDED" 4; return 1; fi
  if [ $n -eq 2 ]; then
    ffmpeg -v error -y "${ins[@]}" -filter_complex "amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.95" -ar 16000 -ac 1 "$dir/audio.wav"
  else
    ffmpeg -v error -y "${ins[@]}" -ar 16000 -ac 1 "$dir/audio.wav"
  fi
  [ -s "$dir/audio.wav" ] || { finish "FAILED: AUDIO" 4; return 1; }
  local secs; secs=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$dir/audio.wav" | cut -d. -f1)
  local dur; dur=$(printf '%dh %02dm' $((secs/3600)) $((secs%3600/60))); [ "$secs" -lt 3600 ] && dur="$((secs/60)) min"
  [ "$secs" -lt 60 ] && dur="${secs} sec"

  # 2. transcript with timestamps (local whisper, nothing leaves the Mac in this step)
  stage "TRANSCRIBING"
  whisper-cli -m "$WMODEL" -f "$dir/audio.wav" -l "${MEETING_LANG:-auto}" -np -sns 2>/dev/null \
    | sed -E 's/^\[([0-9:]+)\.[0-9]+ --> [0-9:.]+\] +/[\1] /; /^[[:space:]]*$/d' > "$dir/transcript.txt"
  ffmpeg -v error -y -i "$dir/audio.wav" -c:a aac -b:a 48k "$dir/audio.m4a" && rm -f "$dir/audio.wav" "$dir/mic.m4a" "$dir/sys.m4a"
  if [ ! -s "$dir/transcript.txt" ]; then finish "NO SPEECH FOUND" 4; return 1; fi

  # 3. notes written by Claude (the transcript is sent to your Claude account for this step)
  stage "WRITING NOTES"
  local when; when=$(date -r "$dir/transcript.txt" '+%A, %-d %B %Y, %H:%M')
  local prompt="You are writing the minutes of a meeting from its transcript (automatic speech recognition, so expect small errors and no speaker names unless people say them). Date: $when. Length: $dur.

Write clear, professional meeting notes in Markdown. Write in English, unless most of the transcript is in another language, in which case use that language. Output ONLY the Markdown, nothing before or after it, in exactly this shape:

# <short specific title for this meeting>

> <2-3 sentence summary of what the meeting was about and its outcome>

## Key points
- the important things that were said, most important first (5-10 bullets, each one complete sentence)

## Decisions
- what was decided (write 'None recorded.' if nothing)

## Action items
| Task | Owner | Due |
|---|---|---|
| one row per task; owner or due is '-' when it was not said |

## Open questions
- things left unresolved (omit this whole section if none)

## Timeline
- [hh:mm:ss] topic discussed, for the main topic changes (4-10 lines)

Rules: only use what is in the transcript, never invent names, numbers or dates. Keep it tight."
  if command -v claude >/dev/null; then
    (cd "$CACHE" && claude -p --model "${MEETING_MODEL:-sonnet}" --max-turns 1 --no-session-persistence "$prompt" < "$dir/transcript.txt") > "$dir/notes.md" 2>"$dir/claude.err"
  fi
  if ! grep -q '^# ' "$dir/notes.md" 2>/dev/null; then
    { echo "# Meeting transcript"; echo; echo "> The summary could not be written, so this is the raw transcript."; echo; echo '## Transcript'; echo; sed 's/$/  /' "$dir/transcript.txt"; } > "$dir/notes.md"
  fi
  sed -i '' -n '/^# /,$p' "$dir/notes.md"                    # drop anything before the title
  local title; title=$(sed -n 's/^# //p' "$dir/notes.md" | head -1)

  # 4. PDF
  stage "MAKING PDF"
  local safe; safe=$(printf '%s' "$title" | tr -cs '[:alnum:]' ' ' | sed 's/^ *//; s/ *$//' | cut -c1-60)
  local pdf="$dir/Meeting notes - ${safe:-meeting}.pdf"
  sed '1,/^# /{/^# /d;}' "$dir/notes.md" | pandoc -f markdown -t typst 2>/dev/null \
    | sed -E 's/columns: \(33\.33%, 33\.33%, 33\.33%\),/columns: (1fr, 24%, 18%),/; s/align: \(auto,auto,auto,\),/align: (left, left, left),/' > "$dir/body.typ"
  sed -e "s|@TITLE@|$(printf '%s' "$title" | sed 's/[\\"#|&]/ /g')|" -e "s|@WHEN@|$when|" -e "s|@DURATION@|$dur|" \
      "$HERE/meeting-notes.typ" > "$dir/notes.typ"
  typst compile "$dir/notes.typ" "$pdf" 2>"$dir/typst.err" || { finish "FAILED: PDF" 4; note "PDF failed, notes are in $dir"; return 1; }
  rm -f "$dir/body.typ" "$dir/notes.typ" "$dir/typst.err" "$dir/claude.err"

  # 5. Telegram (same bot as notify-user)
  if [ "${MEETING_SEND:-1}" = 1 ] && [ -r "$HOME/.config/notify-user/env" ]; then
    stage "SENDING"
    ( set -a; . "$HOME/.config/notify-user/env"; set +a
      chat="${TELEGRAM_HOME_CHANNEL:-${TELEGRAM_ALLOWED_USERS%%,*}}"
      summary=$(awk '/^> /{sub(/^> /,""); print; exit}' "$dir/notes.md" | cut -c1-700)
      curl -s -m 60 "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendDocument" \
        --form-string "chat_id=$chat" -F "document=@$pdf" \
        --form-string "caption=📝 $title
$when · $dur

$summary" | grep -q '"ok":true' ) && { finish "SENT TO TELEGRAM" 3; note "Sent: $title"; rm -f "$dir/stage"; return 0; }
    finish "SAVED (TELEGRAM FAILED)" 4; note "Saved in $dir, Telegram send failed"; return 1
  fi
  finish "SAVED" 3; rm -f "$dir/stage"
}

if [ "$1" = "--process" ]; then process "$2"; exit $?; fi

# (re)build the pill when its source is newer
if [ ! -x "$HUD" ] || [ "$HERE/meeting-hud.swift" -nt "$HUD" ]; then
  swiftc -O "$HERE/meeting-hud.swift" -o "$HUD.new" 2>"$CACHE/build.log" && mv -f "$HUD.new" "$HUD" || { note "Recorder build failed"; exit 1; }
fi

if [ "$1" = "--run" ]; then      # background worker: owns the pill for one meeting
  dir="$ROOT/$(date '+%Y-%m-%d %H.%M')"; mkdir -p "$dir"
  pipe="$CACHE/pill.fifo"; rm -f "$pipe"; mkfifo "$pipe"
  "$HUD" "$dir" > "$pipe" 2>"$CACHE/hud.err" &
  pill=$!
  echo "$pill" > "$PIDF"
  read -r result < "$pipe"                       # waits here for the whole meeting
  rm -f "$PIDF" "$pipe"
  case "$result" in
    STOPPED) process "$dir" "$pill" ;;
    *) rm -rf "$dir" ;;                          # discarded, or the pill died
  esac
  kill -TERM "$pill" 2>/dev/null
  exit 0
fi

# toggle
if [ -f "$PIDF" ] && kill -0 "$(cat "$PIDF")" 2>/dev/null; then
  kill -USR1 "$(cat "$PIDF")"
else
  nohup /bin/bash "$0" --run >/dev/null 2>&1 &
fi
