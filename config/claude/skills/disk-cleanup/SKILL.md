---
name: disk-cleanup
description: Scan Eric's whole Mac for reclaimable disk space (Mole clean/purge/installer dry runs, dev caches, Docker, node_modules, big files, old Downloads), show one ranked report, ask what to clean, then clean only the chosen items and report space freed. Use when Eric says his disk is full, asks to free space, clean up, run mole, or invokes /disk-cleanup.
---

# Disk cleanup

One pass: **scan → report → ask → clean → verify**. Nothing is deleted before Eric picks it.

## 1. Scan (read-only)

Run the scanner in the background (it can take 1–3 minutes) and wait for it:

```bash
taskpolicy -c utility ~/.claude/skills/disk-cleanup/scan.sh > "$SCRATCH/disk-scan.txt" 2>&1
```

`taskpolicy -c utility` keeps it on energy-efficient priority so it doesn't heat the Mac or drain the battery. (Don't use `-b`: background I/O throttling stretched a 100 s scan to 5 minutes.)

(`$SCRATCH` = your scratchpad dir.) It prints: disk usage, `mo clean --dry-run`, `mo purge --dry-run`, `mo installer --dry-run`, dev caches with sizes and safety notes, `docker system df`, `brew cleanup -n`, the biggest `node_modules`, files over 500 MB, Downloads not opened in 60+ days, the biggest folders in `~` and `~/Library`, plus (added 2026-11-26) app data and leftovers (Claude VM image, Docker data and leftover installer, Codex install temp, transcripts, nvim, WeChat/Telegram), every pnpm store version, the biggest Trash items, version snapshots/archives (`_archive`, `handovers`, `before-*`, `replaced-*`), and a Desktop/Downloads/Movies section (biggest items, screen recordings, already-extracted zips, exact duplicate files), and (added 2026-12-01) apps not opened in 90+ days, old Node/Python/Rust versions, the biggest app caches and browser Service Worker storage, big `.git`/`.venv` folders, logs, simulator runtimes and leftover macOS installers. If something big in `~/Library/Application Support` or `Containers` is unexplained, look one level deeper with `du -sh` before reporting.

### Known space hogs on this Mac (from past cleanups)

- **Slide project copies**: the slide workflow keeps full ~650 MB copies of a deck (`~/slides/_archive/replaced-*`, `before-*` snapshots, `~/Desktop/Slide Engine/handovers`, old versions in Trash). In Nov 2026 one handbook took ~23 GB. Always check the snapshots section.
- **Claude app `vm_bundles`** (~10 GB): safe to delete when nothing is running (`pgrep -fl claudevm`); the app downloads it again.
- **Docker Desktop**: `docker system df` fails when Docker isn't running; the data is still in `~/Library/Containers/com.docker.docker` (~8 GB), with a leftover `com.docker.install` (~2 GB).
- **pnpm**: `pnpm store prune` only cleans the store of the active pnpm version; old `store/vNN` folders need `rm -rf`.
- **`mo clean` empties the Trash** permanently. Don't run it unless Eric also picked "Empty Trash"; otherwise run the individual cache commands.
- Moving things to Trash frees **nothing** until the Trash is emptied. Say so in the report.
- **Unused apps**: "last opened" comes from Spotlight; "never" can also mean Spotlight missed it (apps opened by a launcher or CLI). Ask, don't assume.
- **Language versions**: keep the active Node (`node -v`), the pyenv global versions and the default Rust toolchain; the rest are safe to remove with the version manager.
- **Xcode DerivedData lives on the external MobileDev volume** (`~/Library/Developer/Xcode/DerivedData` is a symlink). Mole counts its ~6 GB in "Potential space", so `mo clean` looks much bigger than what the internal disk gets back. Subtract linked folders (scan section "links to other disks") from Mole's total.
- **Old self-updating CLIs**: Claude Code (`~/.local/share/claude/versions`) and Codex (`~/.codex/packages/standalone/releases`) keep each old version (~0.4 GB each). Safe: keep only the one `current`/`~/.local/bin/claude` points to.
- **Docker** `image prune` frees space inside Docker's disk image; the Mac's disk only shrinks once Docker compacts it.
- **Emptying the Trash**: some caches (dotslash's bundled apps) contain read-only files; `chmod -R u+w` them before `rm -rf ~/.Trash/*`.
- macOS itself (System, Preboot, Recovery, VM, admin-only system data) takes ~45 GB that can't be cleaned.

## 2. Report

Show **one table**, biggest first, grouped:

| # | What | Size | Safety |
|---|------|------|--------|

- **Safe**: caches and build output that rebuild themselves (Mole clean, DerivedData, npm/pnpm/yarn/bun/pip/uv/go/Gradle caches, Homebrew cache, Docker build cache and dangling images, `mo purge` artifacts, installers already installed).
- **Check**: things that cost time or data to get back (Docker volumes/images in use, simulators, Ollama/Hugging Face models, Xcode archives, old Downloads, big files, node_modules of active projects).
- **Never touch**: personal documents, photos, iCloud, Mail, Messages, app data in `Application Support` unless it's a known cache, iPhone backups (only mention them).

Start with the headline: current free space and the total that "Safe" would free.

## 3. Ask

Use `AskUserQuestion` (multiSelect) — first option "All safe items (Recommended)", then the biggest individual "Check" items. Up to 4 questions if needed. For big files and old Downloads, list them by name so Eric picks exactly which.

## 4. Clean only what was picked

Prefer the tool's own command over `rm`:

| Item | Command |
|---|---|
| Mole caches/logs | `mo clean </dev/null` (user-level; for the admin-level part tell Eric to run `mo clean` himself — it asks for his password) |
| Project artifacts | `mo purge --yes` |
| Installers | `mo installer` needs a TTY — run it in Eric's terminal with `run_in_terminal`, or move the chosen files to Trash |
| pnpm | `pnpm store prune` |
| npm | `npm cache clean --force` |
| yarn / bun / uv / go | `yarn cache clean` / `bun pm cache rm` / `uv cache clean` / `go clean -cache` |
| Homebrew | `brew cleanup --prune=all` and `brew autoremove` |
| Docker | `docker builder prune -f`, `docker image prune -f` (dangling); `docker system prune -a` only if Eric chose it; never `--volumes` unless he picked volumes by name |
| Simulators | `xcrun simctl delete unavailable` |
| DerivedData etc. | `rm -rf` the exact folder listed in the report |
| Files, Downloads, node_modules | move to Trash with `/usr/bin/trash <path>` (recoverable), not `rm` |
| Claude VM image | check `pgrep -fl -i claudevm` is empty, then `rm -rf ~/Library/Application Support/Claude/vm_bundles/claudevm.bundle` |
| Docker data (Docker not running) | `rm -rf ~/Library/Containers/com.docker.docker` and `~/Library/Application Support/com.docker.install`, only if picked |
| Old pnpm stores | `rm -rf ~/Library/pnpm/store/vNN` for versions that aren't the active pnpm's |
| Desktop/Downloads/Movies | duplicates, extracted zips, old screen recordings: `/usr/bin/trash` each picked file; list them by name in the question. Files modified today may be in use, so flag them |
| Unused apps | `brew uninstall --cask <name>` if Homebrew installed it (check `brew list --cask`), otherwise `/usr/bin/trash /Applications/<App>.app` |
| Old Node / Python / Rust | `nvm uninstall <ver>` / `pyenv uninstall -f <ver>` / `rustup toolchain uninstall <name>` |
| Browser caches | ask before quitting the browser (it ends calls), `osascript -e 'tell application "Brave Browser" to quit'`, then remove `~/Library/Caches/BraveSoftware/Brave-Browser/*/Cache` and `*/Code Cache`; never the profile in Application Support |
| Old Claude Code / Codex versions | `/usr/bin/trash` the old version folders listed (never the current one) |
| Big `.git` | `git -C <repo> gc --prune=now` (lossless; skip `--aggressive` on huge repos, it is slow) |
| `.venv` | `/usr/bin/trash <path>`; recreate with `uv sync` or `python -m venv` |
| Simulator runtimes | `xcrun simctl runtime delete <identifier>` for the picked runtimes |
| Trash | empty only if Eric picked "Empty Trash" explicitly (permanent — say so) |

Rules: only paths that appeared in the scan and that Eric picked; quote paths; never use `sudo`; never touch `/System`, `/Library` (root), or anything outside the picked list. If a command fails, report it and continue with the rest.

## 5. Verify and report

Run `df -h /System/Volumes/Data` again. Report: free space before → after, what was cleaned with sizes, anything skipped or failed, and what Eric can still do himself (e.g. `mo clean` with admin password, emptying Trash).

Then follow the global end-of-task steps (vault-notify subagent: log the cleanup in the vault area for this Mac and send the Telegram notification).
