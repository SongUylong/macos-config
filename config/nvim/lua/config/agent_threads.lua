-- The Threads sidebar, as in Zed: every chat for this project in a column on the far left.
-- Each one shows its title and how long ago it was used; the running ones have a dot.
--   click or Enter   open that thread        n / N   new Claude / Codex thread
--   r                refresh                 q       close the sidebar
-- The list comes from the agent itself (the same saved sessions `claude --resume` shows), for
-- whichever agent the current chat uses. Nothing is polled: it refreshes when opened, when a
-- chat starts and when an answer finishes.
local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("lumen_threads")
local rows = {} -- buffer line -> action
local state = { win = nil, buf = nil, items = {}, loading = false, provider = nil }

local function age(iso)
  if not iso then return "" end
  local y, mo, d, h, mi, s = iso:match("(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  if not y then return "" end
  local utc = os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = s })
  local offset = os.time() - os.time(os.date("!*t") --[[@as osdate]])
  local secs = os.time() - (utc + offset)
  if secs < 90 then return "now" end
  if secs < 3600 then return math.floor(secs / 60) .. "m" end
  if secs < 86400 then return math.floor(secs / 3600) .. "h" end
  if secs < 86400 * 30 then return math.floor(secs / 86400) .. "d" end
  return math.floor(secs / 86400 / 30) .. "mo"
end

local function open_session_ids()
  local ids, current = {}, nil
  local ok, Registry = pcall(require, "agentic.session_registry")
  if not ok then return ids, current end
  for _, s in ipairs(Registry.list()) do
    if s.session_id then ids[s.session_id] = s end
  end
  local cur = Registry.visible_here and Registry.visible_here() or nil
  return ids, cur and cur.session_id or nil
end

local function render()
  local buf = state.buf
  if not buf or not api.nvim_buf_is_valid(buf) then return end
  local width = state.win and api.nvim_win_is_valid(state.win) and api.nvim_win_get_width(state.win) or 30
  local lines, marks = {}, {}
  rows = {}
  local function add(text, hl, action)
    lines[#lines + 1] = text
    if hl then marks[#marks + 1] = { #lines, hl } end
    if action then rows[#lines] = action end
  end
  add("  " .. vim.fn.fnamemodify(vim.fn.getcwd(), ":t"), "LumenThreadProject")
  add("")
  add("  +  New Claude thread", "LumenThreadNew", { new = "claude-agent-acp" })
  add("  +  New Codex thread", "LumenThreadNew", { new = "codex-acp" })
  add("")
  local live, current = open_session_ids()
  if state.loading and #state.items == 0 then add("  loading…", "LumenThreadAge") end
  if not state.loading and #state.items == 0 then add("  No saved threads yet", "LumenThreadAge") end
  for _, item in ipairs(state.items) do
    local title = (item.title or "New thread"):gsub("%s+", " ")
    if vim.fn.strdisplaywidth(title) > width - 6 then title = vim.fn.strcharpart(title, 0, width - 7) .. "…" end
    local mark = item.id == current and "▍ " or (live[item.id] and "● " or "  ")
    add(mark .. "󰚩 " .. title, item.id == current and "LumenThreadCurrent" or "LumenThreadTitle", { id = item.id })
    add("     " .. age(item.updated), "LumenThreadAge", { id = item.id })
  end
  vim.bo[buf].modifiable = true
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  for _, m in ipairs(marks) do
    api.nvim_buf_set_extmark(buf, ns, m[1] - 1, 0, { line_hl_group = m[2] })
  end
end

function M.refresh()
  if not state.win or not api.nvim_win_is_valid(state.win) then return end
  local ok, err = pcall(function()
    local Registry = require("agentic.session_registry")
    local Config = require("agentic.config")
    local source = Registry.current()
    local agent = source and source.agent or require("agentic.acp.agent_instance").get_instance(Config.provider)
    if not agent then return end
    state.loading = true
    render()
    agent:when_ready(function()
      agent:list_sessions(vim.fn.getcwd(), function(result)
        vim.schedule(function()
          state.loading = false
          state.items = {}
          for _, s in ipairs(result and result.sessions or {}) do
            state.items[#state.items + 1] = { id = s.sessionId, title = s.title, updated = s.updatedAt }
          end
          table.sort(state.items, function(a, b) return (a.updated or "") > (b.updated or "") end)
          render()
        end)
      end)
    end, function() state.loading = false vim.schedule(render) end)
  end)
  if not ok then state.loading = false render() vim.notify(tostring(err), vim.log.levels.WARN, { title = "Threads" }) end
end

local function activate(line)
  local action = rows[line]
  if not action then return end
  require("config.layout").leave_review()
  local editor = require("config.agent_live").editor_win()
  if editor then api.nvim_set_current_win(editor) end
  if action.new then
    LumenAgent.chat(action.new)
  elseif action.id then
    local live = open_session_ids()
    local session = live[action.id]
    if session then
      require("agentic.session_registry").show_session(session.session_key, {})
    else
      require("agentic").restore_session_by_id(action.id)
    end
  end
  vim.defer_fn(M.refresh, 1500)
end

function M.is_open() return state.win ~= nil and api.nvim_win_is_valid(state.win) end

function M.close()
  if M.is_open() then pcall(api.nvim_win_close, state.win, true) end
  state.win = nil
end

function M.open()
  local layout = require("config.layout")
  layout.leave_review() -- Threads belongs to the code page
  if M.is_open() then return end
  layout.left("threads") -- one panel on the left at a time
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "lumen_threads"
  local prev = api.nvim_get_current_win()
  vim.cmd("topleft vertical 30split")
  local win = api.nvim_get_current_win()
  api.nvim_win_set_buf(win, buf)
  state.win, state.buf = win, buf
  for opt, value in pairs({ number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", wrap = false,
    cursorline = true, winfixwidth = true, winfixbuf = true, list = false, spell = false,
    winhighlight = "Normal:LumenPanel,NormalNC:LumenPanel,CursorLine:LumenThreadHover,WinBar:LumenPanel,WinBarNC:LumenPanel",
    winbar = "%#LumenThreadHead#  Threads" }) do
    vim.wo[win][opt] = value
  end
  local function map(lhs, fn) vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true }) end
  map("<CR>", function() activate(api.nvim_win_get_cursor(win)[1]) end)
  map("<LeftRelease>", function()
    local mouse = vim.fn.getmousepos()
    if mouse.winid == win and mouse.line > 0 then activate(mouse.line) end
  end)
  map("n", function() activate(3) end)
  map("N", function() activate(4) end)
  map("r", M.refresh)
  map("q", M.close)
  render()
  if api.nvim_win_is_valid(prev) then api.nvim_set_current_win(prev) end
  M.refresh()
end

function M.toggle() if M.is_open() then M.close() else M.open() end end

function M.setup()
  local function paint()
    local set = api.nvim_set_hl
    set(0, "LumenPanel", { bg = "#140d2b", fg = "#f4efff" })
    set(0, "LumenThreadHead", { bg = "#140d2b", fg = "#cbbfff", bold = true })
    set(0, "LumenThreadProject", { fg = "#f4efff", bold = true })
    set(0, "LumenThreadNew", { fg = "#b9a6ff" })
    set(0, "LumenThreadTitle", { fg = "#f4efff" })
    set(0, "LumenThreadCurrent", { fg = "#ffc857", bold = true })
    set(0, "LumenThreadAge", { bg = "#140d2b", fg = "#6b5aa8" })
    set(0, "LumenThreadHover", { bg = "#2d2257" })
  end
  paint()
  api.nvim_create_autocmd("ColorScheme", { callback = paint })
end

return M
