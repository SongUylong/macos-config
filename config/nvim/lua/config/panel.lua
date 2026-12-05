-- The bottom panel: a shell terminal and Claude Code side by side under the code,
-- the way VS Code shows its terminal and Copilot chat.
local M = {}
local HEIGHT = 0.36

-- The shell terminal is remembered once opened. (Looking it up by folder failed when the
-- cursor was inside the panel: there the "project root" is a different folder, so the
-- terminal was not found and Ctrl+` did not close it.)
local term = nil
local root = nil

local function shell_open()
  return term ~= nil and term:buf_valid() and term:win_valid()
end

local function claude_open()
  local ok, term = pcall(require, "claudecode.terminal")
  if not ok then return false end
  local buf = term.get_active_terminal_bufnr()
  return buf ~= nil and vim.fn.bufwinid(buf) ~= -1
end

function M.open()
  if not shell_open() then
    if term ~= nil and term:buf_valid() then
      term:show()
    else
      root = root or LazyVim.root()
      term = Snacks.terminal.open(nil, { cwd = root, win = { position = "bottom", height = HEIGHT, stack = true } })
    end
  end
  vim.schedule(function()
    if not claude_open() then
      require("lazy").load({ plugins = { "claudecode.nvim" } })
      require("claudecode.terminal").open()
    end
    vim.schedule(function()
      local buf = require("claudecode.terminal").get_active_terminal_bufnr()
      local win = buf and vim.fn.bufwinid(buf) or -1
      if win ~= -1 then
        vim.api.nvim_set_current_win(win)
        vim.cmd("startinsert")
      end
    end)
  end)
end

function M.close()
  vim.cmd("stopinsert")
  if claude_open() then pcall(function() require("claudecode.terminal").close() end) end
  if shell_open() then pcall(function() term:hide() end) end
  -- anything left at the bottom that is still a terminal (a stray one) is hidden too
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local buf = vim.api.nvim_win_get_buf(win)
    local sw = vim.w[win].snacks_win
    if vim.bo[buf].buftype == "terminal" and sw and sw.position == "bottom" and #vim.api.nvim_tabpage_list_wins(0) > 1 then
      pcall(vim.api.nvim_win_hide, win)
    end
  end
end

function M.toggle()
  if shell_open() or claude_open() then M.close() else M.open() end
end

return M
