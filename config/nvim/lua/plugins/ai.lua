-- Terminal agents (the older setup, kept as a fallback): Claude Code and Codex running as
-- their own terminal programs inside Neovim. The main agent panel is lua/plugins/agentic.lua.
--   Space a c  Claude terminal     Space a x  Codex terminal     Ctrl+`  shell terminal only
--   ,a / ,d  accept / reject an edit proposed by the Claude terminal
--   ,r  review all changes   ,q  close review   ,n ,p  next / previous change   ,h preview   ,u undo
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
        -- Keep the editor visible to the left of the conversation.
        snacks_win_opts = { position = "right", width = 0.42 },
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
      { ",a", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept Claude's edit" },
      { ",d", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Reject Claude's edit" },
      { ",r", function() require("config.layout").review() end, desc = "Review all changes (again: close)" },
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
    opts = function(_, opts)
      local config = {
        nes = { enabled = false }, -- next-edit suggestions need Copilot, which is off
        cli = {
          mux = { enabled = false },
          win = { layout = "right", split = { width = 0.42 } },
          tools = {
            codex = { cmd = { "codex", "--sandbox", "read-only", "--ask-for-approval", "on-request" } },
            codex_auto = { cmd = { "codex", "--sandbox", "workspace-write", "--ask-for-approval", "never" } },
            claude_review = { cmd = { "claude", "--permission-mode", "manual" } },
            claude_auto = { cmd = { "claude", "--permission-mode", "auto" } },
          },
        },
      }
      require("config.agent_follow").configure(config.cli.tools)
      return vim.tbl_deep_extend("force", opts, config)
    end,
    keys = {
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
