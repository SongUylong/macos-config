#!/usr/bin/env bash
# Lumen Firefox for macOS: textfox + Lumen colours + Lumen start page.
# Port of the Fedora lumen/firefox/install.sh. Safe to run again any time
# (e.g. after a Firefox update, which wipes the start-page config in the app).
# Restart Firefox afterwards.
# Undo: remove <profile>/chrome and <profile>/user.js, and in the app bundle
# Contents/Resources/lumen.cfg and Contents/Resources/defaults/pref/autoconfig.js.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
app="${FIREFOX_APP:-/Applications/Firefox.app}"
base="$HOME/Library/Application Support/Firefox"
[ -d "$app" ] || { echo "Firefox not found at $app (brew install --cask firefox)" >&2; exit 1; }

# Path of the default profile, read from profiles.ini (empty if there is none).
find_profile() {
    [ -f "$base/profiles.ini" ] || return 0
    local rel
    rel="$(awk -F= '/^\[Install/{f=1} f&&/^Default=/{print $2; exit}' "$base/profiles.ini")"
    [ -n "$rel" ] || rel="$(awk -F= '/^\[Profile/{p=""} /^Path=/{p=$2} /^Default=1/{d=1} d&&p{print p; exit}' "$base/profiles.ini")"
    [ -n "$rel" ] || rel="$(awk -F= '/^Path=/{print $2; exit}' "$base/profiles.ini")"
    [ -n "$rel" ] || return 0
    case "$rel" in /*) echo "$rel" ;; *) echo "$base/$rel" ;; esac
}

profile="$(find_profile)"
if [ -z "$profile" ] || [ ! -d "$profile" ]; then
    echo "no Firefox profile yet - starting Firefox headless once to create it"
    "$app/Contents/MacOS/firefox" --headless --screenshot /dev/null about:blank >/dev/null 2>&1 &
    pid=$!
    for _ in $(seq 1 60); do
        profile="$(find_profile)"
        [ -n "$profile" ] && [ -f "$profile/prefs.js" ] && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.5
    done
    sleep 1; kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true
    profile="$(find_profile)"
fi
[ -n "$profile" ] && [ -d "$profile" ] || { echo "no Firefox profile found under $base" >&2; exit 1; }

newtab_url="file://$(printf '%s' "$here/newtab/index.html" | sed 's/ /%20/g')"
fill() { sed "s|@NEWTAB_URL@|$newtab_url|g" "$1"; }

# 1. textfox + Lumen colours + prefs into the profile.
rm -rf "$profile/chrome"
cp -R "$here/textfox/chrome" "$profile/chrome"
cp "$here/config.css" "$profile/chrome/config.css"
{ cat "$here/textfox/user.js"; fill "$here/lumen-prefs.js"; } > "$profile/user.js"
echo "installed into $profile"

# 1b. Bookmarks toolbar: the daily set from policies.json (Firefox adds each one once; ones you
# delete stay deleted only if you also remove them from policies.json). Lives in the app bundle.
if mkdir -p "$app/Contents/Resources/distribution" 2>/dev/null \
   && install -m 644 "$here/policies.json" "$app/Contents/Resources/distribution/policies.json" 2>/dev/null; then
    echo "bookmarks policy installed into $app"
else
    echo "!! could not write the bookmarks policy into $app" >&2
fi

# 2. New tab = Lumen start page. Firefox only allows this from a startup config
# inside the app itself. No sudo is used: a Homebrew cask install is owned by
# you; if macOS refuses, the commands to run by hand are printed instead.
res="$app/Contents/Resources"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
cp "$here/autoconfig/autoconfig.js" "$tmp/autoconfig.js"
fill "$here/autoconfig/lumen.cfg" > "$tmp/lumen.cfg"
# A freshly downloaded app must pass macOS's first-open check untouched,
# otherwise macOS calls it "damaged". Until Firefox has been opened once
# (quarantine flag 0x40 = approved), leave the app alone.
q="$(xattr -p com.apple.quarantine "$app" 2>/dev/null | cut -d';' -f1 || true)"
if cmp -s "$tmp/lumen.cfg" "$res/lumen.cfg" && cmp -s "$tmp/autoconfig.js" "$res/defaults/pref/autoconfig.js"; then
    echo "start-page config already in $app"
elif [ -n "$q" ] && [ $(( 0x$q & 0x40 )) -eq 0 ]; then
    echo "!! Firefox has not been opened yet: open it once (click Open in the macOS" >&2
    echo "   dialog), quit it, then run this script again to set the new-tab page." >&2
elif mkdir -p "$res/defaults/pref" 2>/dev/null \
    && install -m 644 "$tmp/autoconfig.js" "$res/defaults/pref/autoconfig.js" 2>/dev/null \
    && install -m 644 "$tmp/lumen.cfg" "$res/lumen.cfg" 2>/dev/null; then
    echo "start-page config installed into $app"
else
    keep="$here/.autoconfig-filled"; mkdir -p "$keep"; cp "$tmp/autoconfig.js" "$tmp/lumen.cfg" "$keep/"
    cat >&2 <<MSG

!! Could not write inside $app (no permission).
   Everything else is installed; only "new tab = Lumen start page" is missing
   (the home page still works). Either give your terminal the permission in
   System Settings > Privacy & Security > App Management and run this script
   again, or run these two commands yourself:

   sudo install -m 644 "$keep/autoconfig.js" "$res/defaults/pref/autoconfig.js"
   sudo install -m 644 "$keep/lumen.cfg" "$res/lumen.cfg"
MSG
fi
echo "done - restart Firefox"
