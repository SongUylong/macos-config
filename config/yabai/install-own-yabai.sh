#!/bin/bash
# ~/dotfiles/config/yabai/install-own-yabai.sh
#
# Builds and installs our own yabai (~/code/yabai, branch macos27): official yabai plus our
# macOS 27 scripting-addition patch. Installs to /usr/local/bin/yabai, the path skhd, yabairc
# and NotchDock already use. Run it as yourself (not with sudo); it asks for your password.
#
# After a macOS update breaks spaces again: rebuild with this script; if --load-sa still
# fails, the Dock patterns in src/osax/arm64_payload.m need updating.
set -euo pipefail
[ "$(id -u)" != 0 ] || { echo "run as yourself, not with sudo"; exit 1; }

SRC="$HOME/code/yabai"
DST=/usr/local/bin/yabai
SUDOERS=/private/etc/sudoers.d/yabai

cd "$SRC"
[ "$(git branch --show-current)" = macos27 ] || { echo "expected branch macos27 in $SRC"; exit 1; }
[ -z "$(git status --porcelain src)" ] || { echo "uncommitted changes in $SRC/src; commit first"; exit 1; }

echo "==> building $(git log -1 --format='%h %s')"
make install >/dev/null

# Sign with a stable identity so the Accessibility grant survives rebuilds.
ID="${YABAI_SIGN:-$(security find-identity -v -p codesigning | awk -F'"' '/yabai-cert|Apple Development/{print $2; exit}')}"
[ -n "$ID" ] || { echo "no code-signing identity found"; exit 1; }
echo "==> signing with: $ID"
codesign -fs "$ID" bin/yabai
codesign --verify bin/yabai

echo "==> stopping yabai"
"$DST" --stop-service 2>/dev/null || true

echo "==> installing to $DST (password needed)"
sudo install -o root -g wheel -m 755 bin/yabai "$DST"

echo "==> updating $SUDOERS for passwordless --load-sa"
hash=$(shasum -a 256 "$DST" | cut -d' ' -f1)
printf '%s ALL=(root) NOPASSWD: sha256:%s %s --load-sa\n' "$(whoami)" "$hash" "$DST" | sudo tee "$SUDOERS.new" >/dev/null
sudo chmod 0440 "$SUDOERS.new"
sudo visudo -cf "$SUDOERS.new" >/dev/null
sudo mv "$SUDOERS.new" "$SUDOERS"

echo "==> loading the scripting addition"
sudo "$DST" --load-sa && echo "    loaded" || echo "    LOAD FAILED (see Console, filter: yabai-sa)"

echo "==> starting yabai"
"$DST" --start-service

cat <<EOF

Done. If spaces/window shortcuts don't respond, open System Settings ->
Privacy & Security -> Accessibility, remove yabai, add $DST again and turn it on
(the signature changed, so macOS may ask once).
EOF
