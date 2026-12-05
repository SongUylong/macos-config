-- The Zed-style agent panel: a real chat on the right (rendered text, a message box at the
-- bottom, model / mode / effort pickers), speaking the same protocol Zed uses (ACP).
-- It needs the two adapters Zed also uses (claude-agent-acp and codex-acp, global npm packages).
--
--   Ctrl+.   show / hide the agent panel         ,c  new Claude chat    ,x  new Codex chat
--   ,w       Zed layout: files | code | agent    ,b  add this file      ,s  add selection
--   ,l       list chats   ,R  restore an old chat   ,S  stop the agent
-- In the panel:  Enter sends (Ctrl+S while typing) · Shift+Tab changes mode (ask / auto / plan)
--   \m model · \t effort · \s switch agent · 1-4 answer a permission question · q hides it
local M = {}

local function adapter(name)
  local found = vim.fn.exepath(name)
  if found ~= "" then return found end
  -- Neovim started outside a shell does not have nvm's folder on its PATH
  local hits = vim.fn.glob(vim.fn.expand("~/.nvm/versions/node/*/bin/") .. name, false, true)
  return hits[#hits]
end

function M.ready(provider)
  return adapter(provider == "codex-acp" and "codex-acp" or "claude-agent-acp") ~= nil
end

function M.chat(provider)
  if not M.ready(provider) then
    vim.notify("The agent adapter for " .. provider .. " is not installed", vim.log.levels.WARN, { title = "Agent panel" })
    return false
  end
  require("agentic").new_session({ provider = provider, auto_add_to_context = false })
  return true
end

function M.toggle()
  if not M.ready("claude-agent-acp") then return M.chat("claude-agent-acp") end
  require("agentic").toggle({ auto_add_to_context = false })
end

_G.LumenAgent = M

return {
  {
    "carlos-algms/agentic.nvim",
    opts = function()
      return {
        provider = "claude-agent-acp",
        acp_providers = {
          ["claude-agent-acp"] = { command = adapter("claude-agent-acp") or "claude-agent-acp" },
          ["codex-acp"] = { command = adapter("codex-acp") or "codex-acp" },
        },
        windows = { position = "right", width = "40%", input = { height = 8 } },
        diff_preview = { enabled = true, layout = "inline" }, -- proposed edits drawn inside the file
        chat_icons = { user = " ", agent = "󰚩 " },
        message_icons = { thinking = "󰌵", finished = "✔", stopped = "■", error = "✗" },
        diagnostic_icons = { error = "", warn = "", info = "", hint = "󰌵" },
      }
    end,
    init = function()
      local function paint()
        local set = vim.api.nvim_set_hl
        set(0, "AgenticTitle", { bg = "#2d2257", fg = "#ffc857", bold = true })
        set(0, "AgenticDiffAdd", { bg = "#12332f" })
        set(0, "AgenticDiffDelete", { bg = "#3a1530" })
        set(0, "AgenticDiffAddWord", { bg = "#1f5c4a", bold = true })
        set(0, "AgenticDiffDeleteWord", { bg = "#6e2247", bold = true })
        set(0, "AgenticStatusPending", { bg = "#2d2257", fg = "#b9a6ff" })
        set(0, "AgenticStatusCompleted", { bg = "#12332f", fg = "#7cf29a" })
        set(0, "AgenticStatusFailed", { bg = "#3a1530", fg = "#ff5d73" })
        set(0, "AgenticPermissionButtonAllow", { bg = "#7cf29a", fg = "#0d0821", bold = true })
        set(0, "AgenticPermissionButtonReject", { bg = "#ff5d73", fg = "#0d0821", bold = true })
        set(0, "AgenticPermissionButtonInactive", { bg = "#21183f", fg = "#b9a6ff" })
        set(0, "AgenticThinking", { fg = "#6b5aa8", italic = true })
      end
      paint()
      vim.api.nvim_create_autocmd("ColorScheme", { callback = paint })
    end,
    keys = {
      { "<C-.>", function() M.toggle() end, mode = { "n", "i", "x", "t" }, desc = "Agent panel" },
      { ",c", function() M.chat("claude-agent-acp") end, desc = "New Claude chat" },
      { ",x", function() M.chat("codex-acp") end, desc = "New Codex chat" },
      { ",b", function() require("agentic").add_file() end, desc = "Add this file to the chat" },
      { ",s", function() require("agentic").add_selection_or_file_to_context() end, mode = { "n", "x" }, desc = "Add selection to the chat" },
      { ",l", function() require("agentic").select_session() end, desc = "List chats" },
      { ",R", function() require("agentic").restore_session() end, desc = "Restore an old chat" },
      { ",S", function() require("agentic").stop_generation() end, desc = "Stop the agent" },
      { ",D", function() require("agentic").add_buffer_diagnostics() end, desc = "Send this file's problems to the chat" },
      { ",w", function() vim.cmd("Neotree show left") M.toggle() end, desc = "Zed layout: files | code | agent" },
    },
  },
  {
    "MeanderingProgrammer/render-markdown.nvim",
    optional = true,
    opts = function(_, opts)
      opts.file_types = opts.file_types or { "markdown", "norg", "rmd", "org", "codecompanion" }
      if not vim.tbl_contains(opts.file_types, "AgenticChat") then table.insert(opts.file_types, "AgenticChat") end
    end,
  },
}
