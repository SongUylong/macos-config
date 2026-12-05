#!/bin/bash
# disk-cleanup scan: read-only. Prints a report of what is using space and what can be
# cleaned. Deletes nothing.
set -uo pipefail
H="$HOME"
sz() { du -sk "$@" 2>/dev/null | awk '{s+=$1} END {printf "%.1fG", s/1048576}'; }
row() { # label  size  path  safety
  printf '%-34s %8s  %-55s %s\n' "$1" "$2" "$3" "$4"; }
have() { command -v "$1" >/dev/null 2>&1; }
# "ON OTHER DISK" when a path really lives on another volume (e.g. a symlink to /Volumes/MobileDev).
ext() { local r; r=$(cd "$1" 2>/dev/null && pwd -P) || r=$1; [[ "$r" == /Volumes/* ]] && printf 'ON OTHER DISK (%s), frees nothing here; ' "$(echo "${r#/Volumes/}" | cut -d/ -f1)"; }
fmt() { awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; gsub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'; }

echo "== DISK =="
df -h /System/Volumes/Data | awk 'NR==2 {print "Used " $3 " of " $2 " (" $5 "), free " $4}'
echo

echo "== MOLE: caches, logs, leftovers (mo clean --dry-run) =="
mo clean --dry-run </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "⊙|Potential space|Detailed file list" | head -60
echo
echo "== MOLE: project build artifacts (mo purge --dry-run) =="
mo purge --dry-run </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -vE "^\s*$" | tail -15
echo
echo "== MOLE: installers (mo installer --dry-run) =="
mo installer --dry-run </dev/null 2>&1 | sed 's/\x1b\[[0-9;]*[A-Za-z]//g' | grep -vE "^\s*$|Space Select|Enter Confirm" | tail -15
echo

echo "== DEV CACHES & TOOLS =="
printf '%-34s %8s  %-55s %s\n' "ITEM" "SIZE" "PATH" "SAFETY"
for p in \
  "Xcode DerivedData|$H/Library/Developer/Xcode/DerivedData|safe (rebuilt on next build)" \
  "Xcode Archives|$H/Library/Developer/Xcode/Archives|ask (old app builds)" \
  "Xcode iOS DeviceSupport|$H/Library/Developer/Xcode/iOS DeviceSupport|safe (re-downloads)" \
  "iOS Simulators|$H/Library/Developer/CoreSimulator/Devices|use: xcrun simctl delete unavailable" \
  "Simulator caches|$H/Library/Developer/CoreSimulator/Caches|safe" \
  "npm cache|$H/.npm/_cacache|safe" \
  "pnpm store|$H/Library/pnpm/store|safe: pnpm store prune" \
  "yarn cache|$H/Library/Caches/Yarn|safe" \
  "bun cache|$H/.bun/install/cache|safe" \
  "Gradle caches|$H/.gradle/caches|safe (re-downloads)" \
  "Maven repo|$H/.m2/repository|safe (re-downloads)" \
  "CocoaPods cache|$H/Library/Caches/CocoaPods|safe" \
  "pip cache|$H/Library/Caches/pip|safe" \
  "uv cache|$H/.cache/uv|safe: uv cache clean" \
  "Go build cache|$H/Library/Caches/go-build|safe: go clean -cache" \
  "Cargo registry|$H/.cargo/registry|safe (re-downloads)" \
  "Homebrew downloads|$H/Library/Caches/Homebrew|safe: brew cleanup --prune=all" \
  "Hugging Face models|$H/.cache/huggingface|ask (models re-download, large)" \
  "Ollama models|$H/.ollama/models|ask (delete with ollama rm)" \
  "Android SDK|$H/Library/Android/sdk|ask" \
  "Android emulators|$H/.android/avd|ask" \
  "Playwright browsers|$H/Library/Caches/ms-playwright|safe (reinstall if needed)" \
  "Electron/other caches|$H/Library/Caches|mostly safe (mo clean covers it)" \
  "Trash|$H/.Trash|ask: empty Trash" \
  "iOS/iPhone backups|$H/Library/Application Support/MobileSync/Backup|ask (personal data)" \
  ; do
  IFS='|' read -r label path safety <<<"$p"
  [ -e "$path" ] || continue
  s=$(sz "$path"); [ "$s" = "0.0G" ] && continue
  row "$label" "$s" "${path/#$H/~}" "$(ext "$path")$safety"
done
if have docker && docker info >/dev/null 2>&1; then
  echo; echo "-- Docker (docker system df) --"; docker system df 2>/dev/null
fi
have brew && { echo; echo "-- Homebrew: brew cleanup -n would free --"; brew cleanup -n --prune=all 2>/dev/null | tail -1; }
echo

echo "== APP DATA & LEFTOVERS (found in past cleanups) =="
printf '%-34s %8s  %-55s %s\n' "ITEM" "SIZE" "PATH" "SAFETY"
for p in \
  "Claude app VM image|$H/Library/Application Support/Claude/vm_bundles|ask: app re-downloads it (check nothing runs it)" \
  "Claude scratch workspaces|$H/Library/Application Support/Claude/scratch-workspaces|ask (old session scratch)" \
  "Docker Desktop data|$H/Library/Containers/com.docker.docker|ask: wipes all images/containers/volumes" \
  "Docker leftover installer|$H/Library/Application Support/com.docker.install|safe if Docker.app is installed" \
  "Codex runtime install temp|$H/.cache/codex-runtimes/codex-runtime-install-*|safe (failed/leftover installs)" \
  "Claude Code transcripts|$H/.claude/projects|ask (old session history)" \
  "Codex packages|$H/.codex/packages|ask" \
  "Neovim plugins/LSPs|$H/.local/share/nvim|ask (reinstall on launch)" \
  "WeChat data|$H/Library/Containers/com.tencent.xinWeChat|never rm: clear in WeChat > Settings > Storage" \
  "Telegram data|$H/Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram|never rm: clear in Telegram > Settings > Data and Storage" \
  ; do
  IFS='|' read -r label path safety <<<"$p"
  if [[ "$path" == *"*"* ]]; then  # glob paths have no spaces
    # shellcheck disable=SC2086
    compgen -G "$path" >/dev/null || continue; s=$(sz $path)
  else
    [ -e "$path" ] || continue; s=$(sz "$path")
  fi
  [ "$s" = "0.0G" ] && continue
  row "$label" "$s" "${path/#$H/~}" "$safety"
done
# pnpm keeps one store per major version; prune only cleans the active one
for v in "$H/Library/pnpm/store"/v*; do
  [ -d "$v" ] && row "pnpm store $(basename "$v")" "$(sz "$v")" "${v/#$H/~}" "safe; prune only cleans the store of the active pnpm ($(pnpm --version 2>/dev/null)), rm -rf the others"
done
echo "NOTE: mo clean also EMPTIES ~/.Trash (permanent). Don't run it unless Eric also picked Empty Trash."
echo

echo "== TRASH: biggest items =="
du -sk "$H/.Trash"/* 2>/dev/null | sort -rn | head -8 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo

echo "== VERSION SNAPSHOTS / ARCHIVES (full copies of the same project) =="
# Slide work keeps full copies ("before-…" snapshots, handovers, _archive); in Nov 2026 this was ~23 GB.
find "$H/slides" "$H/Desktop" "$H/Documents" "$H/code" -maxdepth 4 -type d \
  \( -name "_archive" -o -name "handovers" -o -name "*before-*" -o -name "*backup*" -o -name "*old-versions*" -o -name "replaced-*" \) \
  -not -path "*/node_modules/*" -prune 2>/dev/null \
  | while read -r d; do du -sk "$d" 2>/dev/null; done | awk '$1 > 204800' | sort -rn | head -15 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo "(check: old versions Eric may not need; move to Trash, then he empties it)"
echo

echo "== DESKTOP / DOWNLOADS / MOVIES =="
for d in Desktop Downloads Movies; do
  echo "-- ~/$d: $(sz "$H/$d") total, biggest items --"
  du -sk "$H/$d"/* 2>/dev/null | sort -rn | head -12 \
    | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
done
echo "-- screen recordings (.mov in Movies/Desktop) --"
find "$H/Movies" "$H/Desktop" -maxdepth 1 -type f -iname "*.mov" 2>/dev/null \
  | while read -r f; do du -sk "$f"; done | sort -rn | head -15 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo "-- zips that were already extracted next to themselves --"
for z in "$H/Desktop"/*.zip "$H/Downloads"/*.zip; do
  [ -f "$z" ] && [ -d "${z%.zip}" ] && printf '%7s  %s  (folder %s exists)\n' "$(sz "$z")" "${z/#$H/~}" "$(basename "${z%.zip}")"
done
echo "-- exact duplicate files > 1 MB (same content; keep one) --"
# Hash only files whose size matches another file's (most files are skipped, so this stays fast).
find "$H/Desktop" "$H/Downloads" "$H/Movies" -type f -size +1M -not -path "*/node_modules/*" -exec stat -f '%z%t%N' {} + 2>/dev/null \
  | awk -F'\t' '{n[$1]++; sz[NR]=$1; p[NR]=$2} END {for (i=1; i<=NR; i++) if (n[sz[i]] > 1) printf "%s%c", p[i], 0}' \
  | xargs -0 md5 -r 2>/dev/null | sort \
  | awk -v h="$H" '{x=$1; $1=""; sub(/^ /,""); p=$0; gsub(h,"~",p); if (x==prev) print "DUP: " p "  ==  " pp; prev=x; pp=p}' | head -40
echo

echo "== node_modules folders (biggest 15) =="
find "$H" -maxdepth 6 -type d -name node_modules -prune \
  -not -path "*/Library/*" -not -path "*/.Trash/*" -not -path "*/.npm/*" 2>/dev/null \
  | while read -r d; do du -sk "$d" 2>/dev/null; done | sort -rn | head -15 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo

echo "== BIG FILES > 500 MB (outside Library) =="
# Prune Library and Trash instead of filtering them: not walking them halves the time.
find "$H" -xdev \( -path "$H/Library" -o -path "$H/.Trash" \) -prune -o -type f -size +500M -print 2>/dev/null \
  | while read -r f; do du -sk "$f" 2>/dev/null; done | sort -rn | head -25 \
  | awk -v h="$H" '$1 > 102400 {s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo "(sizes are real disk use; sparse cache files can look bigger in Finder)"
echo

echo "== PROJECT BUILD FOLDERS > 200 MB (build, dist, .next, target, DerivedData, Pods, .gradle) =="
find "$H/code" "$H/dev" "$H/www" "$H/Projects" -maxdepth 6 -type d \( -name build -o -name dist -o -name .next -o -name target -o -name DerivedData -o -name Pods -o -name .gradle -o -name .turbo -o -name .expo \) -prune \
  -not -path "*/node_modules/*" 2>/dev/null \
  | while read -r d; do du -sk "$d" 2>/dev/null; done | awk '$1 > 204800' | sort -rn | head -20 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo "(safe: rebuilt by the next build)"
echo

echo "== OLD DOWNLOADS (not opened in 60+ days, biggest 20) =="
find "$H/Downloads" -maxdepth 2 -mindepth 1 -atime +60 2>/dev/null \
  | while read -r f; do du -sk "$f" 2>/dev/null; done | sort -rn | head -20 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo

echo "== OLD VERSIONS OF SELF-UPDATING CLIs (the one in use is kept) =="
cur=$(readlink "$H/.local/bin/claude" 2>/dev/null)
for v in "$H/.local/share/claude/versions"/*; do [ -e "$v" ] && [ "$v" != "$cur" ] && du -sk "$v"; done 2>/dev/null | fmt | sed 's/$/  (old Claude Code)/'
cur=$(readlink "$H/.codex/packages/standalone/current" 2>/dev/null)
for v in "$H/.codex/packages/standalone/releases"/*; do [ -d "$v" ] && [ "$v" != "$cur" ] && du -sk "$v"; done 2>/dev/null | fmt | sed 's/$/  (old Codex)/'
echo
echo "== FOLDERS THAT ARE LINKS TO OTHER DISKS (cleaning them frees nothing here) =="
for p in "$H/Library/Developer/Xcode/DerivedData" "$H/Library/Developer/CoreSimulator" "$H/Library/Android" "$H/.gradle"; do
  [ -L "$p" ] && echo "${p/#$H/~} -> $(readlink "$p")"
done
echo "(Mole still counts these in its 'Potential space' total)"
echo

echo "== APPS NOT OPENED IN 90+ DAYS (> 200 MB) =="
now=$(date +%s)
for a in /Applications/*.app "$H/Applications"/*.app; do
  [ -d "$a" ] || continue
  last=$(mdls -raw -name kMDItemLastUsedDate "$a" 2>/dev/null)
  if [ "$last" = "(null)" ] || [ -z "$last" ]; then days="never"; else
    t=$(date -j -f "%Y-%m-%d %H:%M:%S %z" "$last" +%s 2>/dev/null) || continue
    days=$(( (now - t) / 86400 )); [ "$days" -lt 90 ] && continue; fi
  k=$(du -sk "$a" 2>/dev/null | cut -f1); [ "${k:-0}" -lt 204800 ] && continue
  printf '%7.2fG  %s  (last opened: %s per Spotlight)\n' "$(echo "$k/1048576" | bc -l)" "${a/#$H/~}" "$([ "$days" = never ] && echo never || echo "$days days ago")"
done | sort -rn
echo
echo "== OLD LANGUAGE VERSIONS (keep the one in use) =="
[ -d "$H/.nvm/versions/node" ] && { echo "-- nvm Node (current: $(node -v 2>/dev/null)) --"; du -sk "$H/.nvm/versions/node"/* 2>/dev/null | sort -rn | fmt; }
[ -d "$H/.pyenv/versions" ] && { echo "-- pyenv Python (global: $(pyenv global 2>/dev/null | tr '\n' ' ')) --"; du -sk "$H/.pyenv/versions"/* 2>/dev/null | sort -rn | fmt; }
[ -d "$H/.rustup/toolchains" ] && { echo "-- rustup toolchains (default: $(rustup default 2>/dev/null | cut -d' ' -f1)) --"; du -sk "$H/.rustup/toolchains"/* 2>/dev/null | sort -rn | fmt; }
[ -d "$H/.local/share/uv/python" ] && { echo "-- uv Pythons --"; du -sk "$H/.local/share/uv/python"/* 2>/dev/null | sort -rn | fmt; }
echo
echo "== APP CACHES: biggest in ~/Library/Caches =="
du -sk "$H/Library/Caches"/* 2>/dev/null | sort -rn | head -10 | fmt
echo "-- browser site storage (Service Worker caches, can grow to GBs) --"
for b in "BraveSoftware/Brave-Browser" "Google/Chrome" "Arc/User Data" "Microsoft Edge"; do
  for sw in "$H/Library/Application Support/$b"/*/"Service Worker"; do [ -d "$sw" ] && du -sk "$sw"; done
done 2>/dev/null | sort -rn | awk '$1>102400' | fmt
echo
echo "== BIG .git AND .venv FOLDERS IN PROJECTS (> 300 MB) =="
find "$H/code" "$H/dotfiles" -maxdepth 5 -type d \( -name .git -o -name .venv -o -name venv \) -prune 2>/dev/null \
  | while read -r d; do du -sk "$d" 2>/dev/null; done | awk '$1 > 307200' | sort -rn | head -12 | fmt
echo "(.git: git gc --aggressive --prune=now shrinks it; .venv: safe to delete, recreate with uv sync)"
echo
echo "== LOGS & CRASH REPORTS =="
for p in "$H/Library/Logs" "$H/Library/Logs/DiagnosticReports"; do [ -d "$p" ] && du -sk "$p"; done | fmt
echo
echo "== SIMULATOR RUNTIMES (each 5-10 GB; xcrun simctl runtime delete <id>) =="
xcrun simctl runtime list 2>/dev/null | grep -E "iOS|watchOS|tvOS|visionOS|xrOS" | head -10
echo
echo "== macOS INSTALLERS =="
ls -d /Applications/Install\ macOS*.app 2>/dev/null | while read -r a; do du -sk "$a"; done | fmt
echo

echo "== HOME: biggest top-level folders =="
du -sk "$H"/* "$H"/.[!.]* 2>/dev/null | sort -rn | head -15 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo
echo "== ~/Library: biggest folders =="
du -sk "$H/Library"/* 2>/dev/null | sort -rn | head -10 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
du -sk "$H/Library/Application Support"/* "$H/Library/Containers"/* 2>/dev/null | sort -rn | head -12 \
  | awk -v h="$H" '{s=$1; $1=""; sub(/^ /,""); p=$0; sub(h,"~",p); printf "%7.2fG  %s\n", s/1048576, p}'
echo
echo "Scan done. Nothing was deleted."
