-- The agent workshop: Claude Code and Codex inside Neovim, like the Copilot panel in VS Code.
--
-- EASY KEYS (no chords to remember: Ctrl+. is "the AI key", comma is "the AI menu")
--   Ctrl+`   bottom panel: terminal + Claude side by side (press again to hide both)
--   Ctrl+.   show / hide only Claude   (works from anywhere, also from inside the panel)
--   Ctrl+,   show / hide Codex
--   ,        wait a moment and a menu lists everything below
--   ,w  workshop layout (tree + code, panel below)    ,c  Claude     ,x  Codex
--   ,b  give Claude this file                     ,s  send selection / this line
--   ,a  accept Claude's edit    ,d  reject it     ,r  review all changes   ,q  close review
--   ,n  next change   ,p  previous change   ,h  preview this change   ,u  undo this change
-- The older Space-a… keys still work. Files an agent edits reload by themselves.
local function claude_toggle() vim.cmd("ClaudeCode") end
local function codex_toggle() require("sidekick.cli").toggle({ name = "codex", focus = true }) end

return {
  {
    "coder/claudecode.nvim",
    dependencies = { "folke/snacks.nvim" },
    event = "VeryLazy",
    opts = {
      terminal = {
        provider = "snacks",
        auto_close = true,
        -- bottom of the window, next to the shell terminal (Ctrl+` opens both)
        snacks_win_opts = { position = "bottom", height = 0.36, stack = true },
      },
      diff_opts = {
        -- "unified": Claude's edit is drawn inside the file itself, removed lines in red and
        -- new lines in green, like Copilot's edit review. ,a accepts, ,d discards.
        layout = "unified",
        open_in_new_tab = false,
        keep_terminal_focus = false,
        on_new_file_reject = "close_window",
      },
      track_selection = true,
    },
    keys = {
      { "<C-.>", claude_toggle, mode = { "n", "i", "x", "t" }, desc = "Claude panel" },
      { ",c", claude_toggle, desc = "Claude panel" },
      { ",w", function() vim.cmd("Neotree show left") require("config.panel").open() end, desc = "Workshop layout" },
      { ",b", "<cmd>ClaudeCodeAdd %<cr>", desc = "Give Claude this file" },
      { ",s", "<cmd>ClaudeCodeSend<cr>", mode = "x", desc = "Send selection to Claude" },
      { ",s", "V<cmd>ClaudeCodeSend<cr>", mode = "n", desc = "Send this line to Claude" },
      { ",a", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept Claude's edit" },
      { ",d", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Reject Claude's edit" },
      { ",r", "<cmd>DiffviewOpen<cr>", desc = "Review all changes" },
      { ",q", "<cmd>DiffviewClose<cr>", desc = "Close review" },
      { ",n", function() require("gitsigns").nav_hunk("next") end, desc = "Next change" },
      { ",p", function() require("gitsigns").nav_hunk("prev") end, desc = "Previous change" },
      { ",h", function() require("gitsigns").preview_hunk_inline() end, desc = "Preview this change" },
      { ",u", function() require("gitsigns").reset_hunk() end, desc = "Undo this change" },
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
          require("config.panel").open()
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
      { "<C-,>", codex_toggle, mode = { "n", "i", "x", "t" }, desc = "Codex panel" },
      { ",x", codex_toggle, desc = "Codex panel" },
      { "<leader>ax", codex_toggle, desc = "Codex panel" },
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
  {
    "folke/which-key.nvim",
    opts = { spec = { { ",", group = "AI workshop", icon = "󰚩" } } },
  },
}
