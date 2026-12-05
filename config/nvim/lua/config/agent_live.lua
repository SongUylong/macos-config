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
local ns_pre = api.nvim_create_namespace("lumen_agent_preview")
local pending_new = {} -- buf -> true: a file the agent is creating, shown before it exists on disk
local last_line = {} -- buf -> line of its newest change (where to scroll when it is shown again)
local last_win      -- the code window used last time
local MAX_LINES = 20000
local HOLD_MS = 1200 -- a file just edited keeps the window this long before a read may replace it
M.log = {}

function M.is_active() return active end

local function note(s)
  M.log[#M.log + 1] = os.date("%H:%M:%S ") .. s
  if #M.log > 200 then table.remove(M.log, 1) end
end
M.note = note

local function text_of(buf)
  if api.nvim_buf_line_count(buf) > MAX_LINES then return nil end
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
end

function M.remember(buf)
  if api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" then before[buf] = text_of(buf) end
end

-- the main code window: the largest window showing a normal file. If none shows a file right now
-- (the plugin leaves an empty preview buffer behind after proposing a new file, or the start
-- screen is up), the window used last time is taken again, so follow does not stop.
local SIDE = { "^Agentic", "^neo%-tree", "^lumen_", "^snacks_", "^trouble", "^qf$", "^help$", "^Diffview" }
local function usable(win)
  if not win or not api.nvim_win_is_valid(win) or api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage() then return false end
  if api.nvim_win_get_config(win).relative ~= "" or vim.wo[win].winfixbuf then return false end
  local buf = api.nvim_win_get_buf(win)
  local bt, ft = vim.bo[buf].buftype, vim.bo[buf].filetype
  if bt == "terminal" or bt == "quickfix" or bt == "prompt" or bt == "help" then return false end
  for _, pat in ipairs(SIDE) do if ft:match(pat) then return false end end
  return true
end

function M.editor_win()
  local best, area = nil, 0
  for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
    if usable(win) and vim.bo[api.nvim_win_get_buf(win)].buftype == "" then
      local a = api.nvim_win_get_width(win) * api.nvim_win_get_height(win)
      if a > area then best, area = win, a end
    end
  end
  if not best and usable(last_win) then best = last_win end
  if not best then -- any plain window that is not a side panel
    for _, win in ipairs(api.nvim_tabpage_list_wins(0)) do
      if usable(win) then
        local a = api.nvim_win_get_width(win) * api.nvim_win_get_height(win)
        if a > area then best, area = win, a end
      end
    end
  end
  last_win = best or last_win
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

-- the buffer's text changed on disk and was reloaded. Returns true when it moved the view.
function M.changed(buf)
  if not api.nvim_buf_is_valid(buf) then return false end
  local prev, new = before[buf], text_of(buf)
  before[buf] = new
  if not new or prev == new then return false end
  if active and base[buf] == nil then base[buf] = prev or "" end
  local hunks = mark(buf, active and base[buf] or prev)
  -- scroll to the newest change (compared with a moment ago), not to the first change of the task
  local newest = prev and vim.diff(prev, new, { result_type = "indices" })
  local h = (type(newest) == "table" and newest[1]) or (hunks and hunks[1])
  if not h then return false end
  last_line[buf] = math.max(1, h[3])
  reveal(buf, last_line[buf])
  last_edit = vim.uv.now()
  fade(buf)
  return true
end

local function git_head(path)
  local dir = vim.fn.fnamemodify(path, ":h")
  local out = vim.fn.systemlist({ "git", "-C", dir, "show", "HEAD:./" .. vim.fn.fnamemodify(path, ":t") })
  return vim.v.shell_error == 0 and (table.concat(out, "\n") .. "\n") or ""
end

-- The buffer for exactly this file. (vim.fn.bufnr(path) treats the path as a pattern: it picks
-- page.tsx for page.ts and cannot find folders like app/[id]/, so it is not used.)
local function buffer_for(path)
  local real = vim.uv.fs_realpath(path) or path
  for _, buf in ipairs(api.nvim_list_bufs()) do
    local name = api.nvim_buf_get_name(buf)
    if name ~= "" and (vim.bo[buf].buftype == "" or pending_new[buf]) and (name == path or name == real or vim.uv.fs_realpath(name) == real) then return buf end
  end
  return vim.fn.bufadd(path)
end

-- put `path` in `win`. Returns the buffer and whether it was loaded just now; nil if it failed.
local function bring(path, win)
  local buf = buffer_for(path)
  local fresh = not api.nvim_buf_is_loaded(buf)
  if fresh then
    local ok, err = pcall(vim.fn.bufload, buf) -- no swap-file question, unlike :edit
    if not ok then note("could not load " .. path .. ": " .. tostring(err)) return nil end
    vim.bo[buf].buflisted = true
    M.remember(buf)
  end
  if api.nvim_win_get_buf(win) ~= buf then
    local ok, err = pcall(api.nvim_win_set_buf, win, buf)
    if not ok then note("could not show " .. path .. ": " .. tostring(err)) return nil end
  end
  return buf, fresh
end

-- the agent is looking at `path`: bring it into the code window, nothing more.
-- A file it has just edited keeps the window for a moment, so a read does not hide the edit.
-- Returns false when it was held back (the caller may try again on the next update).
function M.peek(path)
  local win = M.editor_win()
  if not win then note("peek skipped (no code window): " .. path) return false end
  if typing_in(win) then note("peek skipped (typing): " .. path) return false end
  if vim.uv.now() - last_edit < HOLD_MS then note("peek held (recent edit): " .. path) return false end
  local buf = bring(path, win)
  if not buf then return false end
  if active and base[buf] == nil then base[buf] = text_of(buf) or "" end
  note("peek " .. path)
  return true
end

-- where `old` (the text the agent is about to replace) sits in the buffer; its first and last
-- lines may be parts of lines. Returns the first line number, or nil.
local function find_block(buf, old)
  local m = #old
  while m > 1 and old[m] == "" do m = m - 1 end
  if m == 0 or (m == 1 and old[1] == "") then return nil end
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  for i = 1, #lines - m + 1 do
    local ok
    if m == 1 then
      ok = lines[i]:find(old[1], 1, true) ~= nil
    else
      ok = lines[i]:sub(-#old[1]) == old[1] or old[1] == ""
      for j = 2, m - 1 do
        if not ok then break end
        ok = lines[i + j - 1] == old[j]
      end
      ok = ok and lines[i + m - 1]:sub(1, #old[m]) == old[m]
    end
    if ok then return i, m end
  end
end

local function plus_lines(new, cap)
  local virt = {}
  if #new > 1 and new[#new] == "" then new = vim.list_slice(new, 1, #new - 1) end -- the text ended with a line break
  for i = 1, math.min(#new, cap) do virt[#virt + 1] = { { "+ " .. new[i]:gsub("\t", "  "), "LumenAgentAdd" } } end
  if #new > cap then virt[#virt + 1] = { { ("+ … %d more lines"):format(#new - cap), "LumenAgentAdd" } } end
  return virt
end

local function drop(buf) -- remove a never-created file's buffer without closing its window
  pending_new[buf] = nil
  if not api.nvim_buf_is_valid(buf) then return end
  api.nvim_buf_clear_namespace(buf, ns_pre, 0, -1)
  if vim.fn.filereadable(api.nvim_buf_get_name(buf)) == 1 then return end
  local ok = pcall(function() require("snacks").bufdelete({ buf = buf, force = true }) end)
  if not ok and #vim.fn.win_findbuf(buf) == 0 then pcall(api.nvim_buf_delete, buf, { force = true }) end
end

-- The agent has started an edit that is not on disk yet: show what is coming, in place.
--   existing file: jump to the lines being replaced (red) with the new text under them (green)
--   new file:      open it right away with the text being written (green)
-- Returns false when it was held back, so the caller can try again.
function M.preview(path, diff)
  local win = M.editor_win()
  if not win then note("preview skipped (no code window): " .. path) return false end
  if typing_in(win) then note("preview skipped (typing): " .. path) return false end
  if vim.uv.now() - last_edit < HOLD_MS then note("preview held (recent edit): " .. path) return false end
  local exists = vim.fn.filereadable(path) == 1
  local buf = bring(path, win)
  if not buf then return false end
  if not exists then
    pending_new[buf] = true
    -- Not a "real" file buffer until the agent has written it: otherwise Neovim notices the
    -- file appearing on disk and asks "W13: file has been created after editing started".
    vim.bo[buf].buftype = "nofile"
    vim.bo[buf].swapfile = false
  end
  if active and base[buf] == nil then base[buf] = exists and (text_of(buf) or "") or "" end
  api.nvim_buf_clear_namespace(buf, ns_pre, 0, -1)
  if vim.b[buf]._agentic_inline_diff_owner then return true end -- the plugin is drawing its own preview (asking permission)
  local new, old = diff and diff.new or {}, diff and diff.old or {}
  if not exists then
    local virt = #new > 0 and plus_lines(new, 150) or { { { "✦ the agent is writing this file…", "LumenAgentAdd" } } }
    pcall(api.nvim_buf_set_extmark, buf, ns_pre, 0, 0, { virt_lines = virt })
    note("preview new file " .. path .. " (" .. #new .. " lines)")
    return true
  end
  local at, m = find_block(buf, old)
  if not at then
    if #old == 0 and #new > 0 then -- the whole file is being rewritten
      pcall(api.nvim_buf_set_extmark, buf, ns_pre, 0, 0, { virt_lines = plus_lines(new, 60), virt_lines_above = true })
      reveal(buf, 1)
    end
    note("preview " .. path .. " (place not found)")
    return true
  end
  for l = at, at + m - 1 do
    pcall(api.nvim_buf_set_extmark, buf, ns_pre, l - 1, 0, { line_hl_group = "LumenAgentDel", sign_text = "▎", sign_hl_group = "LumenAgentDelSign", priority = 210 })
  end
  if #new > 0 then pcall(api.nvim_buf_set_extmark, buf, ns_pre, at + m - 2, 0, { virt_lines = plus_lines(new, 60) }) end
  reveal(buf, at)
  note(("preview %s line %d (-%d +%d)"):format(path, at, m, #new))
  return true
end

-- the edit failed or was refused: take the preview away again
function M.cancel_preview(path)
  for buf in pairs(pending_new) do
    if api.nvim_buf_is_valid(buf) and api.nvim_buf_get_name(buf) == path then drop(buf) end
  end
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_loaded(buf) and api.nvim_buf_get_name(buf) == path then api.nvim_buf_clear_namespace(buf, ns_pre, 0, -1) end
  end
end

-- the agent finished writing `path`: show it with its changes marked
function M.show(path)
  local win = M.editor_win()
  if not win then return note("show skipped (no code window): " .. path) end
  if typing_in(win) then return note("show skipped (typing): " .. path) end
  local buf, fresh = bring(path, win)
  if not buf then return end
  api.nvim_buf_clear_namespace(buf, ns_pre, 0, -1)
  if pending_new[buf] then -- it was opened before it existed: read it from disk now, all of it is new
    pending_new[buf] = nil
    vim.bo[buf].buftype = ""
    api.nvim_buf_call(buf, function() vim.cmd("silent! edit!") end)
    M.remember(buf)
    base[buf] = ""
    fresh = true
  end
  note("show " .. path .. (fresh and " (opened)" or ""))
  if fresh then
    -- never seen before the edit: compare with the last committed version
    if base[buf] == nil then base[buf] = git_head(path) end
    local hunks = mark(buf, base[buf])
    if hunks then last_line[buf] = math.max(1, hunks[1][3]) reveal(buf, last_line[buf]) end
    last_edit = vim.uv.now()
    fade(buf)
    return
  end
  if vim.bo[buf].modified then
    note("not reloaded (you have unsaved changes): " .. path)
  else
    vim.cmd("silent! checktime " .. buf) -- reload -> FileChangedShellPost -> M.changed
  end
  last_edit = vim.uv.now()
  vim.schedule(function()
    if not api.nvim_buf_is_valid(buf) then return end
    if M.changed(buf) then return end
    -- already reloaded a moment ago (by the live-reload timer) while another file was on
    -- screen: the marks are there, but this window has not been moved to the change yet
    if active and base[buf] and not last_line[buf] then
      local hunks = mark(buf, base[buf])
      if hunks then last_line[buf] = math.max(1, hunks[1][3]) end
    end
    if last_line[buf] then reveal(buf, last_line[buf]) end
  end)
end

-- a task starts: from now on every change is kept marked until the task ends
function M.task_begin()
  active = true
  base = {}
  last_line = {}
  last_edit = 0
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
  last_line = {}
  for buf in pairs(pending_new) do drop(buf) end
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if api.nvim_buf_is_valid(buf) then
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
      api.nvim_buf_clear_namespace(buf, ns_pre, 0, -1)
    end
  end
  note("task end")
end

function M.setup()
  local function paint()
    api.nvim_set_hl(0, "LumenAgentEdit", { bg = "#1a3a36" })
    api.nvim_set_hl(0, "LumenAgentEditSign", { fg = "#7cf29a", bold = true })
    api.nvim_set_hl(0, "LumenAgentDel", { bg = "#3a1530", fg = "#ff9aa8" })
    api.nvim_set_hl(0, "LumenAgentDelSign", { fg = "#ff5d73", bold = true })
    api.nvim_set_hl(0, "LumenAgentAdd", { bg = "#1a3a36", fg = "#b8f7c8" })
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
  api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) before[ev.buf] = nil base[ev.buf] = nil last_line[ev.buf] = nil pending_new[ev.buf] = nil end })
  api.nvim_create_user_command("AgentFollowLog", function()
    vim.notify(#M.log == 0 and "nothing followed yet" or table.concat(vim.list_slice(M.log, math.max(1, #M.log - 40)), "\n"), vim.log.levels.INFO, { title = "Agent follow log" })
  end, {})
end

return M
