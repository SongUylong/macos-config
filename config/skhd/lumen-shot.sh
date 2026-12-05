#!/bin/bash
# Opt+Shift+S: Lumen Shot. The screen freezes and dims; drag an area and it is
# copied to the clipboard as a PNG. Click = the whole monitor, Esc = cancel.
# Builds lumen-shot.swift into ~/.cache/lumen-shot/ when the source is newer.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DIR="$HOME/.cache/lumen-shot"; mkdir -p "$DIR"
BIN="$DIR/lumen-shot"

if [ ! -x "$BIN" ] || [ "$HERE/lumen-shot.swift" -nt "$BIN" ]; then
  if ! swiftc -O "$HERE/lumen-shot.swift" -o "$BIN.new" 2>"$DIR/build.log"; then
    osascript -e 'display notification "Build failed, see ~/.cache/lumen-shot/build.log" with title "Lumen Shot"' >/dev/null 2>&1
    [ $# -eq 0 ] && exec /usr/sbin/screencapture -c -i   # the plain macOS picker still works
    exit 1
  fi
  mv -f "$BIN.new" "$BIN"
fi

"$BIN" "$@"
status=$?
# Could not freeze the screen (e.g. no Screen Recording permission yet): use the macOS picker.
[ $status -ne 0 ] && [ $# -eq 0 ] && exec /usr/sbin/screencapture -c -i
exit $status
