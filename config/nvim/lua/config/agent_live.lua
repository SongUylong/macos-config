-- Watching an agent code, the way Copilot edits show up in VS Code:
--   * the file an agent just changed opens in the editor (your cursor stays in the chat)
--   * the lines it changed light up for a moment and the view scrolls to them
-- Nothing runs on a timer here: it reacts to reloads and to the agent's own tool hooks.
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("lumen_agent_live")
local before = {} -- buf -> text as last seen on disk
local MAX_LINES = 20000

local function text_of(buf)
  if api.nvim_buf_line_count(buf) > MAX_LINES then return nil end
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
end

function M.remember(buf)
  if api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" then before[buf] = text_of(buf) end
end

-- the main code window: the largest window showing a normal file
function M.editor_win()
  local best, area = nil, 0
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    local buf = api.nvim_win_get_buf(win)
    if api.nvim_win_get_config(win).relative == "" and vim.bo[buf].buftype == "" and not vim.wo[win].winfixbuf then
      local a = api.nvim_win_get_width(win) * api.nvim_win_get_height(win)
      if a > area then best, area = win, a end
    end
  end
  return best
end

local function flash(buf, first, last)
  last = math.min(last, api.nvim_buf_line_count(buf))
  if first > last then return end
  for l = first, last do
    pcall(api.nvim_buf_set_extmark, buf, ns, l - 1, 0, { line_hl_group = "LumenAgentEdit", sign_text = "▎", sign_hl_group = "LumenAgentEditSign", priority = 200 })
  end
end

local function reveal(buf, line)
  -- scroll every window showing the file, except one you are typing in
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local typing = win == api.nvim_get_current_win() and vim.fn.mode():match("^[iR]")
    if not typing then
      pcall(api.nvim_win_set_cursor, win, { math.max(1, math.min(line, api.nvim_buf_line_count(buf))), 0 })
      api.nvim_win_call(win, function() vim.cmd("normal! zz") end)
    end
  end
end

local function fade(buf)
  vim.defer_fn(function()
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_clear_namespace(buf, ns, 0, -1) end
  end, 4000)
end

-- the buffer was reloaded from disk: light up what changed
function M.changed(buf)
  local old, new = before[buf], text_of(buf)
  before[buf] = new
  if not old or not new or old == new then return end
  local hunks = vim.diff(old, new, { result_type = "indices" })
  if type(hunks) ~= "table" or #hunks == 0 then return end
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, h in ipairs(hunks) do
    local start, count = h[3], h[4]
    if count == 0 then flash(buf, math.max(1, start), math.max(1, start)) else flash(buf, start, start + count - 1) end
  end
  reveal(buf, math.max(1, hunks[1][3]))
  fade(buf)
end

-- an agent finished a write to `path`: show that file in the editor
function M.show(path, anchor)
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and api.nvim_buf_is_loaded(buf) then
    local win = M.editor_win()
    if win and api.nvim_win_get_buf(win) ~= buf and not (win == api.nvim_get_current_win() and vim.fn.mode():match("^[iR]")) then
      api.nvim_win_set_buf(win, buf)
    end
    vim.cmd("silent! checktime " .. buf) -- reload -> FileChangedShellPost -> M.changed
    -- when the text was already reloaded (or written through Neovim), compare it here
    vim.schedule(function() if api.nvim_buf_is_valid(buf) then M.changed(buf) end end)
    return
  end
  local win = M.editor_win()
  if not win or (win == api.nvim_get_current_win() and vim.fn.mode():match("^[iR]")) then return end
  api.nvim_win_call(win, function() vim.cmd("silent! edit " .. vim.fn.fnameescape(path)) end)
  buf = api.nvim_win_get_buf(win)
  M.remember(buf)
  -- a file opened fresh has no "before": mark the text the agent wrote, when we know it
  if not anchor or anchor == "" then
    local rel = vim.fn.fnamemodify(path, ":.")
    local head = vim.fn.systemlist({ "git", "show", "HEAD:./" .. rel })
    local old = vim.v.shell_error == 0 and (table.concat(head, "\n") .. "\n") or ""
    local hunks = vim.diff(old, text_of(buf) or "", { result_type = "indices" })
    if type(hunks) == "table" and #hunks > 0 and #hunks < 200 then
      for _, h in ipairs(hunks) do flash(buf, math.max(1, h[3]), math.max(1, h[3] + math.max(h[4], 1) - 1)) end
      reveal(buf, math.max(1, hunks[1][3]))
      fade(buf)
    end
    return
  end
  local first = anchor and anchor:match("[^\n]+")
  if first and #first > 3 then
    local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
    for i, l in ipairs(lines) do
      if l:find(first, 1, true) then
        local _, n = anchor:gsub("\n", "")
        flash(buf, i, i + n)
        reveal(buf, i)
        fade(buf)
        break
      end
    end
  end
end

-- the agent is looking at `path`: bring it into the code window, nothing more
function M.peek(path)
  local win = M.editor_win()
  if not win or (win == api.nvim_get_current_win() and vim.fn.mode():match("^[iR]")) then return end
  if api.nvim_buf_get_name(api.nvim_win_get_buf(win)) == path then return end
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and api.nvim_buf_is_loaded(buf) then
    api.nvim_win_set_buf(win, buf)
  else
    api.nvim_win_call(win, function() vim.cmd("silent! edit " .. vim.fn.fnameescape(path)) end)
    M.remember(api.nvim_win_get_buf(win))
  end
end

function M.setup()
  local function paint()
    api.nvim_set_hl(0, "LumenAgentEdit", { bg = "#1a3a36" })
    api.nvim_set_hl(0, "LumenAgentEditSign", { fg = "#7cf29a", bold = true })
  end
  paint()
  -- files opened before this ran (the one named on the command line, a restored session)
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) then M.remember(buf) end
  end
  local group = api.nvim_create_augroup("lumen_agent_live", { clear = true })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = paint })
  -- A reload also fires BufReadPost, before FileChangedShellPost: keep the older text for the comparison.
  api.nvim_create_autocmd("BufReadPost", { group = group, callback = function(ev) if not before[ev.buf] then M.remember(ev.buf) end end })
  api.nvim_create_autocmd("BufWritePost", { group = group, callback = function(ev) M.remember(ev.buf) end })
  api.nvim_create_autocmd("FileChangedShellPost", { group = group, callback = function(ev) vim.schedule(function() M.changed(ev.buf) end) end })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) before[ev.buf] = nil end })
end

return M
