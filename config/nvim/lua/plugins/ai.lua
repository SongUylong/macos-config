-- The agent workshop: Claude Code and Codex inside Neovim, like the Copilot panel in VS Code.
--   <leader>ac  Claude panel (right side)      <leader>ax  Codex panel
--   <leader>aw  workshop layout: file tree | code | Claude
--   <leader>ab  give Claude the current file   <leader>as  send the selection (visual mode)
--   <leader>aa  accept Claude's proposed edit  <leader>ad  reject it
--   <leader>gv  review every file changed since the last commit   <leader>gV  close the review
-- Files an agent edits reload by themselves (see config/autocmds.lua), and changed lines show
-- in the gutter: ]h / [h jump between changes, <leader>ghp previews one.
return {
  {
    "coder/claudecode.nvim",
    dependencies = { "folke/snacks.nvim" },
    event = "VeryLazy",
    opts = {
      terminal = {
        split_side = "right",
        split_width_percentage = 0.38,
        provider = "snacks",
        auto_close = true,
      },
      diff_opts = {
        auto_close_on_accept = true,
        vertical_split = true,
        open_in_current_tab = true,
        keep_terminal_focus = false,
      },
      track_selection = true,
    },
    keys = {
      { "<leader>a", nil, desc = "AI" },
      { "<leader>ac", "<cmd>ClaudeCode<cr>", desc = "Claude panel" },
      { "<leader>af", "<cmd>ClaudeCodeFocus<cr>", desc = "Focus Claude" },
      { "<leader>ar", "<cmd>ClaudeCode --resume<cr>", desc = "Resume a Claude session" },
      { "<leader>aC", "<cmd>ClaudeCode --continue<cr>", desc = "Continue last Claude session" },
      { "<leader>am", "<cmd>ClaudeCodeSelectModel<cr>", desc = "Choose Claude model" },
      { "<leader>ab", "<cmd>ClaudeCodeAdd %<cr>", desc = "Give Claude this file" },
      { "<leader>as", "<cmd>ClaudeCodeSend<cr>", mode = "v", desc = "Send selection to Claude" },
      { "<leader>as", "<cmd>ClaudeCodeTreeAdd<cr>", desc = "Give Claude this file", ft = { "neo-tree", "oil", "minifiles" } },
      { "<leader>aa", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept Claude's edit" },
      { "<leader>ad", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Reject Claude's edit" },
      {
        "<leader>aw",
        function()
          vim.cmd("Neotree show left")
          vim.cmd("ClaudeCode")
        end,
        desc = "Workshop layout (tree | code | Claude)",
      },
    },
  },
  {
    -- Codex (and any other terminal agent) in the same kind of side panel
    "folke/sidekick.nvim",
    opts = {
      nes = { enabled = false }, -- next-edit suggestions need Copilot, which is off
      cli = { mux = { enabled = false }, win = { layout = "right", split = { width = 70 } } },
    },
    keys = {
      { "<leader>ax", function() require("sidekick.cli").toggle({ name = "codex", focus = true }) end, desc = "Codex panel" },
      { "<leader>aX", function() require("sidekick.cli").select() end, desc = "Choose an agent" },
      { "<leader>ap", function() require("sidekick.cli").prompt() end, mode = { "n", "x" }, desc = "Agent prompt menu" },
      { "<leader>at", function() require("sidekick.cli").send({ msg = "{this}" }) end, mode = { "n", "x" }, desc = "Send this to the agent" },
    },
  },
  {
    "sindrets/diffview.nvim",
    cmd = { "DiffviewOpen", "DiffviewClose", "DiffviewFileHistory" },
    opts = { enhanced_diff_hl = true, view = { default = { winbar_info = true } } },
    keys = {
      { "<leader>gv", "<cmd>DiffviewOpen<cr>", desc = "Review all changes" },
      { "<leader>gV", "<cmd>DiffviewClose<cr>", desc = "Close review" },
      { "<leader>gH", "<cmd>DiffviewFileHistory %<cr>", desc = "History of this file" },
    },
  },
}
