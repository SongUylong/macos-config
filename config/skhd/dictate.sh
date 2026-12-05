#!/bin/bash
# Ctrl+Space dictation: first press shows a floating waveform pill and records,
# second press transcribes locally with whisper.cpp, copies to the clipboard
# and pastes at the cursor (DICTATE_PASTE=0 to only copy).
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DIR="$HOME/.cache/dictate"; mkdir -p "$DIR"
MODEL="${DICTATE_MODEL:-$HOME/.local/share/whisper/ggml-large-v3-turbo-q5_0.bin}"
[ -f "$MODEL" ] || MODEL="$HOME/.local/share/whisper/ggml-base.en.bin"
HUD="$DIR/dictate-hud"; PID="$DIR/hud.pid"; WAV="$DIR/rec.wav"

note() { osascript -e "display notification \"$1\" with title \"Dictation\"" >/dev/null 2>&1; }

# (re)build the HUD when the source is newer than the binary
if [ ! -x "$HUD" ] || [ "$HERE/dictate-hud.swift" -nt "$HUD" ]; then
  swiftc -O "$HERE/dictate-hud.swift" -o "$HUD" 2>"$DIR/build.log" || { note "HUD build failed"; exit 1; }
fi

# Speed: the model (570 MB) stays loaded in a local whisper-server instead of being read from
# disk for every clip. It starts when recording starts, so it is warm by the time you stop,
# and it exits by itself after 10 minutes without dictation.
PORT=8177; SRV="$DIR/server.pid"; USED="$DIR/server.used"
LANG_="${DICTATE_LANG:-en}"     # fixed language: auto-detect guesses wrong on short clips
# Words whisper should expect: steers spelling of names and keeps punctuation and capitals.
PROMPT="${DICTATE_PROMPT:-Hello. This is a dictated message about software, code and my Mac: Claude, Claude Code, Codex, GitHub, macOS, Firefox, Telegram, yabai, kitty, Next.js, TypeScript.}"
server_up() { curl -s -m 0.3 -o /dev/null "http://127.0.0.1:$PORT/"; }
start_server() {
  touch "$USED"
  server_up && return 0
  [ -f "$MODEL" ] && command -v whisper-server >/dev/null || return 1
  nohup whisper-server -m "$MODEL" --host 127.0.0.1 --port $PORT -l "$LANG_" -nt -sns >/dev/null 2>&1 &
  echo $! > "$SRV"
  # stop it after 10 idle minutes (one check a minute)
  ( srv=$!; while kill -0 $srv 2>/dev/null; do
      sleep 60
      [ $(( $(date +%s) - $(stat -f %m "$USED" 2>/dev/null || echo 0) )) -ge 600 ] && kill $srv 2>/dev/null
    done ) >/dev/null 2>&1 &
  disown -a 2>/dev/null
}
clean() {   # one line, no "[BLANK_AUDIO]" / "(music)" style noise markers
  sed -E 's/\[[^]]*\]//g; s/\([^)]*\)//g' | tr '\n' ' ' | sed -E 's/[[:space:]]+/ /g; s/^ //; s/ $//'
}
transcribe() {
  local bytes dur ctx out
  bytes=$(stat -f %z "$WAV" 2>/dev/null || echo 0)
  dur=$(( (bytes - 44) / 32000 ))                 # 16 kHz mono 16-bit -> seconds
  [ "$bytes" -lt 12000 ] && return 0              # under ~0.4 s: nothing was said
  # Short clips do not need the full 30 s window; a smaller one is 2-4x faster.
  ctx=$(( dur * 75 + 600 )); [ $ctx -ge 1500 ] && ctx=0
  touch "$USED"
  if server_up || { start_server; for _ in $(seq 40); do server_up && break; sleep 0.1; done; server_up; }; then
    out=$(curl -s -m 60 "http://127.0.0.1:$PORT/inference" -F "file=@$WAV" -F response_format=text \
            -F temperature=0 -F "language=$LANG_" -F "audio_ctx=$ctx" --form-string "prompt=$PROMPT" 2>/dev/null)
  fi
  [ -z "$out" ] && out=$(whisper-cli -m "$MODEL" -f "$WAV" -l "$LANG_" -nt -np -sns --prompt "$PROMPT" 2>/dev/null)
  printf '%s' "$out" | clean
}

if [ -f "$PID" ] && kill -0 "$(cat "$PID")" 2>/dev/null; then
  hud=$(cat "$PID"); rm -f "$PID"
  kill -USR1 "$hud"                                   # stop recording, show dots
  for _ in $(seq 100); do [ -f "$WAV.done" ] && break; sleep 0.02; done
  if [ -f "$MODEL" ]; then text=$(transcribe)
  else text=""; note "No whisper model in ~/.local/share/whisper"; fi
  kill -TERM "$hud" 2>/dev/null
  if [ -n "$text" ]; then
    printf '%s' "$text" | pbcopy                       # stays on the clipboard too
    [ "${DICTATE_PASTE:-1}" = 1 ] && osascript -e 'tell application "System Events" to keystroke "v" using command down' >/dev/null 2>&1
  fi
else
  rm -f "$WAV" "$WAV.done"
  "$HUD" "$WAV" >/dev/null 2>&1 &
  echo $! > "$PID"
  start_server                                         # warm the model while you speak
fi
