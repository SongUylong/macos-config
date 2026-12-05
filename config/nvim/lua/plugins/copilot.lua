-- GitHub Copilot is OFF (2026-12-05): the signed-in GitHub account's Copilot subscription
-- ended, and Copilot answered every start with a "Your subscription has ended" prompt.
-- To turn it back on after renewing or signing in with another account:
--   1. :LazyExtras  -> enable "ai.copilot" (and "ai.sidekick" for next-edit suggestions)
--   2. change `enabled = false` to `true` below, restart, then run :Copilot auth
return {
  {
    "zbirenbaum/copilot.lua",
    enabled = false,
    opts = {
      copilot_node_command = "/opt/homebrew/opt/node@22/bin/node",
    },
  },
  { "fang2hou/blink-copilot", enabled = false },
  { "folke/sidekick.nvim", enabled = false },
}
