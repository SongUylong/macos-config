---
description: Commit the dotfiles and push a snapshot to macos-config
---
In `~/dotfiles` (branch `macos`):

1. Run `git status --short`. If nothing changed, say so and stop.
2. Check the changes hold no secrets (keys, tokens, passwords, `.env` values). If any do, stop and tell me.
3. Commit everything with a short message that says what changed. $ARGUMENTS
4. Push a history-free snapshot (the full history must never be pushed):
   `c=$(git commit-tree 'HEAD^{tree}' -p macos-config/main -m "<same message>") && git push -q macos-config "${c}:refs/heads/main" && git fetch -q macos-config`
5. Reply with one line: the snapshot hash and what it contains.
