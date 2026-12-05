-- Watching an agent code, the way Zed shows an agent's edits:
--   * the file the agent is working on is brought into the code window (your cursor stays put)
--   * lines it added or changed are green, lines it removed are shown in red above them
--   * while a task runs, everything it has changed so far STAYS marked; the marks are cleared
--     when the task finishes
-- Nothing runs on a timer here: it reacts to reloads and to the agent's own tool calls.
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("lumen_agent_live")
local before = {} -- buf -> text as last seen (to find the newest change)
local base = {}   -- buf -> text when the running task first met the file (to mark all its changes)
local active = false
local last_edit = 0
local MAX_LINES = 20000
M.log = {}

local function note(s)
  M.log[#M.log + 1] = os.date("%H:%M:%S ") .. s
  if #M.log > 200 then table.remove(M.log, 1) end
end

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

local function typing_in(win)
  return win == api.nvim_get_current_win() and vim.fn.mode():match("^[iR]") ~= nil
end

local function reveal(buf, line)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if not typing_in(win) then
      pcall(api.nvim_win_set_cursor, win, { math.max(1, math.min(line, api.nvim_buf_line_count(buf))), 0 })
      api.nvim_win_call(win, function() vim.cmd("normal! zz") end)
    end
  end
end

-- draw every difference between `old` and the buffer: green for new lines, red for removed ones
local function mark(buf, old)
  local new = text_of(buf)
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  if not old or not new or old == new then return nil end
  local hunks = vim.diff(old, new, { result_type = "indices" })
  if type(hunks) ~= "table" or #hunks == 0 or #hunks > 400 then return nil end
  local old_lines = vim.split(old, "\n", { plain = true })
  local count = api.nvim_buf_line_count(buf)
  for _, h in ipairs(hunks) do
    local os_, oc, ns_, nc = h[1], h[2], h[3], h[4]
    for l = ns_, math.min(ns_ + nc - 1, count) do
      if nc > 0 then
        pcall(api.nvim_buf_set_extmark, buf, ns, l - 1, 0, { line_hl_group = "LumenAgentEdit", sign_text = "▎", sign_hl_group = "LumenAgentEditSign", priority = 200 })
      end
    end
    if oc > 0 then
      local virt = {}
      for i = os_, math.min(os_ + oc - 1, os_ + 29) do
        virt[#virt + 1] = { { "- " .. (old_lines[i] or ""):gsub("\t", "  "), "LumenAgentDel" } }
      end
      if oc > 30 then virt[#virt + 1] = { { ("- … %d more removed lines"):format(oc - 30), "LumenAgentDel" } } end
      local row, above = ns_ - 1, true
      if nc == 0 then row, above = ns_ - 1, false end -- pure removal: show it after the line it followed
      if row < 0 then row, above = 0, true end
      pcall(api.nvim_buf_set_extmark, buf, ns, math.min(row, count - 1), 0, { virt_lines = virt, virt_lines_above = above })
    end
  end
  return hunks
end

local function fade(buf)
  if active then return end -- during a task the marks stay
  vim.defer_fn(function()
    if not active and api.nvim_buf_is_valid(buf) then api.nvim_buf_clear_namespace(buf, ns, 0, -1) end
  end, 4000)
end

-- the buffer's text changed on disk and was reloaded
function M.changed(buf)
  local prev, new = before[buf], text_of(buf)
  before[buf] = new
  if not new or prev == new then return end
  if active and base[buf] == nil then base[buf] = prev or "" end
  local hunks = mark(buf, active and base[buf] or prev)
  if not hunks then return end
  -- scroll to the newest change (compared with a moment ago), not to the first change of the task
  local newest = prev and vim.diff(prev, new, { result_type = "indices" }) or hunks
  local target = (type(newest) == "table" and newest[1] or hunks[1])[3]
  reveal(buf, math.max(1, target))
  last_edit = vim.uv.now()
  fade(buf)
end

local function git_head(path)
  local dir = vim.fn.fnamemodify(path, ":h")
  local out = vim.fn.systemlist({ "git", "-C", dir, "show", "HEAD:./" .. vim.fn.fnamemodify(path, ":t") })
  return vim.v.shell_error == 0 and (table.concat(out, "\n") .. "\n") or ""
end

local function bring(path, win)
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and api.nvim_buf_is_loaded(buf) then
    if api.nvim_win_get_buf(win) ~= buf then api.nvim_win_set_buf(win, buf) end
    return buf, false
  end
  api.nvim_win_call(win, function() vim.cmd("silent! edit " .. vim.fn.fnameescape(path)) end)
  buf = api.nvim_win_get_buf(win)
  M.remember(buf)
  return buf, true
end

-- the agent is looking at `path`: bring it into the code window, nothing more.
-- A file it has just edited keeps the window for a few seconds, so reads do not hide the edit.
function M.peek(path)
  local win = M.editor_win()
  if not win or typing_in(win) then return end
  if vim.uv.now() - last_edit < 3000 then return note("peek skipped (recent edit): " .. path) end
  local buf = bring(path, win)
  if active and base[buf] == nil then base[buf] = text_of(buf) or "" end
  note("peek " .. path)
end

-- the agent finished writing `path`: show it with its changes marked
function M.show(path)
  local win = M.editor_win()
  if not win or typing_in(win) then return note("show skipped (typing): " .. path) end
  local buf, fresh = bring(path, win)
  note("show " .. path .. (fresh and " (opened)" or ""))
  if fresh then
    -- never seen before the edit: compare with the last committed version
    if base[buf] == nil then base[buf] = git_head(path) end
    local hunks = mark(buf, base[buf])
    if hunks then reveal(buf, math.max(1, hunks[1][3])) end
    last_edit = vim.uv.now()
    fade(buf)
    return
  end
  vim.cmd("silent! checktime " .. buf) -- reload -> FileChangedShellPost -> M.changed
  vim.schedule(function() if api.nvim_buf_is_valid(buf) then M.changed(buf) end end)
end

-- a task starts: from now on every change is kept marked until the task ends
function M.task_begin()
  active = true
  base = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" then
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
      base[buf] = text_of(buf)
      before[buf] = base[buf]
    end
  end
  note("task begin")
end

-- the task is over: clear the marks (git signs in the margin and Review still show the changes)
function M.task_end()
  active = false
  base = {}
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_valid(buf) then api.nvim_buf_clear_namespace(buf, ns, 0, -1) end
  end
  note("task end")
end

function M.setup()
  local function paint()
    api.nvim_set_hl(0, "LumenAgentEdit", { bg = "#1a3a36" })
    api.nvim_set_hl(0, "LumenAgentEditSign", { fg = "#7cf29a", bold = true })
    api.nvim_set_hl(0, "LumenAgentDel", { bg = "#3a1530", fg = "#ff9aa8" })
  end
  paint()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) then M.remember(buf) end
  end
  local group = api.nvim_create_augroup("lumen_agent_live", { clear = true })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = paint })
  -- A reload also fires BufReadPost, before FileChangedShellPost: keep the older text for the comparison.
  api.nvim_create_autocmd("BufReadPost", { group = group, callback = function(ev) if not before[ev.buf] then M.remember(ev.buf) end end })
  api.nvim_create_autocmd("BufWritePost", { group = group, callback = function(ev) M.remember(ev.buf) end })
  api.nvim_create_autocmd("FileChangedShellPost", { group = group, callback = function(ev) vim.schedule(function() M.changed(ev.buf) end) end })
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) before[ev.buf] = nil base[ev.buf] = nil end })
  api.nvim_create_user_command("AgentFollowLog", function()
    vim.notify(#M.log == 0 and "nothing followed yet" or table.concat(vim.list_slice(M.log, math.max(1, #M.log - 40)), "\n"), vim.log.levels.INFO, { title = "Agent follow log" })
  end, {})
end

return M
