-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")
--
---- lua/config/autocmds.lua

vim.api.nvim_create_autocmd({ "BufRead", "BufNewFile" }, {
  pattern = { ".env", ".env.*" },
  callback = function()
    vim.bo.filetype = "conf"
  end,
})

-- Live view of agent edits: when Claude or Codex changes a file on disk, the open buffer
-- reloads by itself (no "file changed" prompt) and a short note names the file.
vim.opt.autoread = true
local live = vim.api.nvim_create_augroup("lumen_live_reload", { clear = true })
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "TermLeave", "TermClose" }, {
  group = live,
  callback = function()
    if vim.fn.mode() ~= "c" and vim.fn.getcmdwintype() == "" then
      vim.cmd("silent! checktime")
    end
  end,
})
vim.api.nvim_create_autocmd("FileChangedShellPost", {
  group = live,
  callback = function(ev)
    -- a visible file shows its changed lines lit up (config/agent_live.lua); only say so for hidden ones
    if #vim.fn.win_findbuf(ev.buf) == 0 then
      vim.notify("updated: " .. vim.fn.fnamemodify(ev.file, ":~:."), vim.log.levels.INFO, { title = "Agent edit" })
    end
  end,
})
-- While an agent panel (any terminal) is open, look for changes twice a second so edits
-- appear as they are written. With no terminal open the timer does nothing.
local watch = vim.uv.new_timer()
watch:start(500, 500, vim.schedule_wrap(function()
  if vim.fn.mode() == "c" or vim.fn.getcmdwintype() ~= "" then return end
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if (vim.bo[b].buftype == "terminal" or vim.bo[b].filetype == "AgenticChat") and vim.api.nvim_buf_is_loaded(b) then
      vim.cmd("silent! checktime")
      return
    end
  end
end))

-- When Claude proposes an edit, say how to answer it and paint the change clearly.
vim.api.nvim_create_autocmd("User", {
  pattern = "ClaudeCodeDiffOpened",
  callback = function()
    vim.notify("Click  ✓ Accept  or  ✗ Discard  above the file", vim.log.levels.INFO, { title = "Claude proposes an edit" })
  end,
})
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    vim.api.nvim_set_hl(0, "ClaudeCodeInlineDiffAdd", { bg = "#12332f" })
    vim.api.nvim_set_hl(0, "ClaudeCodeInlineDiffDelete", { bg = "#3a1530" })
    vim.api.nvim_set_hl(0, "ClaudeCodeInlineDiffAddSign", { fg = "#7cf29a", bold = true })
    vim.api.nvim_set_hl(0, "ClaudeCodeInlineDiffDeleteSign", { fg = "#ff5d73", bold = true })
  end,
})

-- Clickable toolbar above code windows (Panel, Claude, Codex, Accept, Discard, ...)
require("config.toolbar").setup()
require("config.tabline").setup()
require("config.layout").setup()
require("config.agent_live").setup()
require("config.agent_threads").setup()
