-- The bottom panel: a shell terminal and Claude Code side by side under the code,
-- the way VS Code shows its terminal and Copilot chat.
local M = {}
local HEIGHT = 0.36

local function shell()
  return Snacks.terminal.get(nil, { cwd = LazyVim.root(), create = false })
end

local function shell_open()
  local t = shell()
  return t ~= nil and t:win_valid()
end

local function claude_open()
  local ok, term = pcall(require, "claudecode.terminal")
  if not ok then return false end
  local buf = term.get_active_terminal_bufnr()
  return buf ~= nil and vim.fn.bufwinid(buf) ~= -1
end

function M.open()
  if not shell_open() then
    Snacks.terminal.toggle(nil, { cwd = LazyVim.root(), win = { position = "bottom", height = HEIGHT, stack = true } })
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
  if claude_open() then require("claudecode.terminal").close() end
  local t = shell()
  if t and t:win_valid() then t:hide() end
  vim.cmd("stopinsert")
end

function M.toggle()
  if shell_open() or claude_open() then M.close() else M.open() end
end

return M
