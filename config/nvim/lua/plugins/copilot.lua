-- GitHub Copilot is OFF (2026-12-05): the signed-in GitHub account's Copilot subscription
-- ended, and Copilot answered every start with a "Your subscription has ended" prompt.
-- To turn it back on after renewing: :LazyExtras -> enable "ai.copilot", change
-- `enabled = false` to `true` below, restart, then run :Copilot auth
return {
  { "zbirenbaum/copilot.lua", enabled = false, opts = { copilot_node_command = "/opt/homebrew/opt/node@22/bin/node" } },
  { "fang2hou/blink-copilot", enabled = false },
}
