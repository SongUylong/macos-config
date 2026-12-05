-- The Zed-style agent panel: a real chat on the right (rendered text, a message box at the
-- bottom, model / mode / effort pickers), speaking the same protocol Zed uses (ACP).
-- It needs the two adapters Zed also uses (claude-agent-acp and codex-acp, global npm packages).
--
--   Ctrl+.   show / hide the agent panel         ,c  new Claude chat    ,x  new Codex chat
--   ,w       Zed layout: files | code | agent    ,b  add this file      ,s  add selection
--   ,t       Threads sidebar (all chats for this project)   ,W  threads | files | code | agent
--   ,l       list chats   ,R  restore an old chat   ,S  stop the agent
-- In the panel:  Enter sends (Ctrl+S while typing) · Shift+Tab changes mode (ask / auto / plan)
--   \m model · \t effort · \s switch agent · 1-4 answer a permission question · q hides it
local M = _G.LumenAgent or {} -- one shared copy, even if this file is read twice
_G.LumenAgent = M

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
  pcall(function() require("config.layout").leave_review() end) -- the agent lives on the code page
  if not M.ready(provider) then
    vim.notify("The agent adapter for " .. provider .. " is not installed", vim.log.levels.WARN, { title = "Agent panel" })
    return false
  end
  M.attached = {}
  require("agentic").new_session({ provider = provider, auto_add_to_context = false })
  vim.defer_fn(function()
    if vim.bo.filetype:match("^Agentic") then M.attach_current() end
  end, 400)
  return true
end

function M.toggle()
  pcall(function() require("config.layout").leave_review() end)
  if not M.ready("claude-agent-acp") then return M.chat("claude-agent-acp") end
  require("agentic").toggle({ auto_add_to_context = false })
  vim.defer_fn(function()
    if vim.bo.filetype:match("^Agentic") then M.attach_current() end
  end, 200)
end

-- Zed-style panel headers. The chips are clickable: each one presses the panel's own key
-- (mode = Shift+Tab, effort = \t, model = \m, options = \o) in the window that was clicked.
local press = {
  mode = "<S-Tab>", effort = "<localleader>t", model = "<localleader>m", options = "<localleader>o",
  agent = "<localleader>s", send = "<CR>", chats = "<localleader>l",
}

function _G.LumenAgentClick(id)
  local what = ({ "mode", "effort", "model", "options", "agent", "send", "chats", "new", "hide", "follow", "stop" })[id]
  if what == "chats" then return require("config.agent_threads").toggle() end
  if what == "follow" then
    M.follow = not M.follow
    vim.notify(M.follow and "Following the agent: files it touches open in the editor" or "Follow is off", vim.log.levels.INFO, { title = "Agent" })
    return vim.cmd("redrawstatus!")
  end
  if what == "stop" then return M.stop() end
  local win = vim.fn.getmousepos().winid
  if win ~= 0 and vim.api.nvim_win_is_valid(win) then pcall(vim.api.nvim_set_current_win, win) end
  vim.cmd("stopinsert")
  vim.schedule(function()
    if what == "new" then return require("agentic").new_session_with_provider({ auto_add_to_context = false }) end
    if what == "hide" then return require("agentic").close() end
    local keys = vim.api.nvim_replace_termcodes(press[what], true, false, true)
    vim.api.nvim_feedkeys(keys, "m", false)
  end)
end

-- Is the agent working right now?
function M.running()
  local ok, reg = pcall(require, "agentic.session_registry")
  local s = ok and reg.current and reg.current()
  return (s and s.is_generating) and true or false
end

-- Stop the agent mid-task (the red Stop button, or ,S). The chat stays; just send a new message.
function M.stop()
  local was = M.running()
  pcall(function() require("agentic").stop_generation() end)
  pcall(require("config.agent_live").task_end)
  vim.cmd("redrawstatus!")
  vim.notify(was and "Agent stopped" or "The agent is not running", vim.log.levels.INFO, { title = "Agent" })
end

local function chip(id, label, hl)
  return ("%%#%s#%%%d@v:lua.LumenAgentClick@ %s %%X%%#LumenPanel# "):format(hl or "LumenChip", id, (label:gsub("%%", "%%%%")))
end

local function short(name)
  if not name then return nil end
  return (name:gsub(" ACP", ""):gsub(" Agent", ""))
end

-- The plugin centres whatever a header returns. To get Zed's "title left, buttons right" the
-- header is an expression that pads itself to the full width of its window.
local last = {}

local function spread(left, right)
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  local function width(t) return vim.api.nvim_eval_statusline(t, { winid = win, use_winbar = true }).width end
  local pad = vim.api.nvim_win_get_width(win) - width(left) - width(right) - 2
  return "%#LumenPanel#" .. left .. "%#LumenPanel#" .. string.rep(" ", math.max(1, pad)) .. right
end

function _G.LumenAgentBar(kind)
  local st = last[kind]
  if kind == "chat" then
    local who = short(st and st:get_provider_name()) or "Agent"
    local used = st and st:get_context_used()
    return spread("%#LumenAgentTitle#󰚩 " .. who .. "%#LumenAgentDim#" .. (used and ("  " .. used .. " used") or ""),
      chip(10, "󰓾", M.follow and "LumenChipGo" or "LumenChipDim") .. chip(7, "󰋚", "LumenChipDim") .. chip(8, "+", "LumenChipDim") .. chip(4, "⋯", "LumenChipDim") .. chip(9, "✕", "LumenChipDim"))
  end
  local who = short(st and st:get_provider_name()) or "the agent"
  local mode, effort, model = st and st:get_mode_name(), st and st:get_thought_level_name(), st and st:get_model_name()
  local right = ""
  if mode then right = right .. chip(1, mode .. " ▾") end
  if effort then right = right .. chip(2, effort .. " ▾") end
  if model then right = right .. chip(3, model .. " ▾") end
  right = right .. (M.running() and chip(11, "■ Stop", "LumenChipStop") or chip(6, "➤", "LumenChipGo"))
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  local room = vim.api.nvim_win_get_width(win) - vim.api.nvim_eval_statusline(right, { winid = win, use_winbar = true }).width - 3
  local hint = "Message " .. who .. " · @ file · / command"
  if vim.fn.strdisplaywidth(hint) > room then hint = "Message " .. who end
  if vim.fn.strdisplaywidth(hint) > room then hint = "" end
  return spread("%#LumenAgentDim#" .. hint, right)
end

function M.chat_header(_, st) last.chat = st or last.chat return "%{%v:lua.LumenAgentBar('chat')%}" end
function M.input_header(_, st) last.input = st or last.input return "%{%v:lua.LumenAgentBar('input')%}" end

M.edited = {}

-- Follow the agent, like Zed's follow button: whatever file the agent is reading or editing
-- is brought into the code window; edits light up when they land. The 󰓾 chip in the panel
-- title turns it off and on. It never moves a window you are typing in.
if M.follow == nil then M.follow = true end
local calls = {} -- tool call id -> { kind, path }
function M.reset_calls() calls = {} end
local READS = { read = true, search = true, fetch = true, think = true }

local function abs(path)
  if not path or path == "" then return nil end
  path = vim.fn.fnamemodify(path, ":p")
  return vim.fn.filereadable(path) == 1 and path or nil
end

-- Files changed by shell commands never show up as an edit. When the agent finishes, ask git
-- what changed since the message was sent and treat those the same way.
local function changed_since(t0)
  local out = vim.fn.systemlist({ "git", "status", "--porcelain", "-uall" })
  if vim.v.shell_error ~= 0 then return {} end
  local root = vim.fn.systemlist({ "git", "rev-parse", "--show-toplevel" })[1] or vim.fn.getcwd()
  local files = {}
  for _, line in ipairs(out) do
    local rel = line:sub(4):gsub("^.* %-> ", ""):gsub('^"(.*)"$', "%1")
    local path = root .. "/" .. rel
    local st = vim.uv.fs_stat(path)
    if st and st.type == "file" and st.mtime.sec >= t0 then files[#files + 1] = path end
  end
  return files
end

-- A shell command just finished. If it wrote files (a script, sed, a formatter), show the
-- most recently changed ones the same way as a normal edit.
M.seen = M.seen or {}
function M.after_shell()
  local since = (M.sent_at or os.time()) - 1
  local fresh = {}
  for _, path in ipairs(changed_since(since)) do
    local st = vim.uv.fs_stat(path)
    local stamp = st and (st.mtime.sec .. "." .. st.mtime.nsec .. ":" .. st.size) or ""
    if M.seen[path] ~= stamp then
      M.seen[path] = stamp
      M.edited[path] = true
      fresh[#fresh + 1] = { path = path, at = st and (st.mtime.sec + st.mtime.nsec / 1e9) or 0 }
    end
  end
  if #fresh == 0 then return end
  table.sort(fresh, function(a, b) return a.at < b.at end)
  -- reload everything that is open (their marks update), then put the newest one on screen
  vim.cmd("silent! checktime")
  require("config.agent_live").show(fresh[#fresh].path)
end

function M.on_tool(msg)
  if not M.follow or type(msg) ~= "table" then return end
  local id = msg.tool_call_id or msg.toolCallId
  local call = id and calls[id] or {}
  call.kind = msg.kind or call.kind
  call.path = msg.file_path or call.path
  if id then calls[id] = call end
  if call.kind == "execute" and msg.status == "completed" then return M.after_shell() end
  if not call.path or call.path == "" then return end
  local path = vim.fn.fnamemodify(call.path, ":p")
  local exists = vim.fn.filereadable(path) == 1
  local live = require("config.agent_live")
  call.diff = msg.diff or call.diff
  if msg.status == "failed" then call.over = true return live.cancel_preview(path) end
  if READS[call.kind or ""] then
    -- if it was held back (you were typing, or an edit was just shown) the next update tries again
    if exists and not call.shown then call.shown = live.peek(path) end
  elseif msg.status == "completed" then
    call.over = true
    if not exists then return live.cancel_preview(path) end
    M.edited[path] = true
    live.show(path)
  elseif call.kind == "edit" then
    -- the edit is on its way (not on disk yet): show it in the file now, and again as more of it arrives
    local sig = call.diff and (#call.diff.new .. ":" .. #call.diff.old) or "-"
    if call.sig == sig then return end
    local function try()
      if call.over or call.sig == sig then return true end
      if live.preview(path, call.diff) then call.sig = sig return true end
    end
    if not try() and not call.retry then
      call.retry = true
      vim.defer_fn(function() call.retry = nil try() end, 1300)
    end
  elseif exists and not call.shown then
    call.shown = live.peek(path)
  end
end


-- The agent should know what you are looking at, as in Zed:
--   * the file in the code window is attached to the message you are about to write
--     (it shows in the small Files list above the message box; press d on it to remove it)
--   * the first message of a chat also says which files are open and where the cursor is
M.attached = M.attached or {}

local function current_code()
  if M.code_buf and vim.api.nvim_buf_is_valid(M.code_buf) then return M.code_buf end
  local win = require("config.agent_live").editor_win()
  return win and vim.api.nvim_win_get_buf(win) or nil
end

local function is_code(buf)
  return vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= ""
    and vim.fn.filereadable(vim.api.nvim_buf_get_name(buf)) == 1
end

function M.attach_current()
  local code_buf = current_code()
  if not code_buf or not is_code(code_buf) or M.attached[code_buf] then return end
  M.attached[code_buf] = true
  pcall(function() require("agentic").add_files_to_context({ files = { code_buf }, focus_prompt = false }) end)
end

function M.first_prompt_context()
  local lines = {}
  local code_buf = current_code()
  if code_buf and is_code(code_buf) then
    local win = vim.fn.bufwinid(code_buf)
    local where = win ~= -1 and (", cursor on line " .. vim.api.nvim_win_get_cursor(win)[1]) or ""
    lines[#lines + 1] = "The user's editor (Neovim) is showing: " .. vim.fn.fnamemodify(vim.api.nvim_buf_get_name(code_buf), ":.") .. where .. "."
  end
  local others = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if buf ~= code_buf and vim.bo[buf].buflisted and is_code(buf) and #others < 15 then
      others[#others + 1] = vim.fn.fnamemodify(vim.api.nvim_buf_get_name(buf), ":.")
    end
  end
  if #others > 0 then lines[#lines + 1] = "Other files open in tabs: " .. table.concat(others, ", ") .. "." end
  if #lines > 0 then lines[#lines + 1] = 'When the user says "this file" or "the current file", they mean the file attached to their message, or the one the editor is showing.' end
  -- The editor follows the agent through its file tools, so ask it to use them.
  vim.list_extend(lines, {
    "",
    "You are running inside the user's Neovim. The editor follows your work live: each file you read or edit with your file tools opens in their code window, with your changes marked line by line. Work so they can watch:",
    "- Read files with your Read tool (and search with Grep/Glob), not with shell commands such as cat, sed -n, head, tail or grep.",
    "- Change files only with your Edit and Write tools. Do not edit or create files from the shell: no sed -i, no python/perl/node scripts or heredocs that write files, no echo/cat redirection into files.",
    "- Make one focused edit per tool call, a file at a time, rather than one script that rewrites many files.",
    "- Keep the shell for running things: tests, builds, linters, formatters, git, installs.",
    "- Only if a change truly cannot be done with the file tools (a bulk rename across dozens of files, generated code), use the shell and say which files you changed.",
  })
  return table.concat(lines, "\n")
end

function M.track()
  local group = vim.api.nvim_create_augroup("lumen_agent_context", { clear = true })
  vim.api.nvim_create_autocmd("BufEnter", { group = group, callback = function(ev)
    if is_code(ev.buf) and vim.api.nvim_win_get_config(0).relative == "" then M.code_buf = ev.buf end
  end })
  vim.api.nvim_create_autocmd({ "WinEnter", "BufEnter", "InsertEnter" }, { group = group, callback = function()
    if vim.bo.filetype == "AgenticInput" then vim.schedule(M.attach_current) end
  end })
  local cur = vim.api.nvim_get_current_buf()
  if is_code(cur) then M.code_buf = cur end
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
        windows = (function()
          -- a solid panel colour, like Zed's side panels (the code window keeps the starry glass)
          local panel = { winhighlight = "Normal:LumenPanel,NormalNC:LumenPanel,WinBar:LumenPanel,WinBarNC:LumenPanel,SignColumn:LumenPanel,EndOfBuffer:LumenPanel" }
          return {
            position = "right", width = "40%",
            chat = { win_opts = panel }, input = { height = 8, win_opts = panel },
            code = { win_opts = panel }, files = { win_opts = panel },
            diagnostics = { win_opts = panel }, todos = { win_opts = panel },
          }
        end)(),
        headers = { chat = M.chat_header, input = M.input_header },
        -- @ files and / commands come through blink (the completion menu the rest of Neovim
        -- uses); the plugin's own popup was being covered by it.
        file_picker = { enabled = true, auto_trigger = false },
        slash_commands = { auto_trigger = false },
        hooks = {
          -- Follow the agent: every file it edits opens in the code window, the view moves to
          -- the change and the changed lines light up (lua/config/agent_live.lua).
          on_file_edit = function(data) M.edited[data.filepath] = true end,
          on_prompt_submit = function()
            M.edited = {} M.attached = {} M.seen = {} M.sent_at = os.time()
            M.reset_calls()
            pcall(require("config.agent_live").task_begin)
            vim.schedule(function() vim.cmd("redrawstatus!") end)
          end,
          before_first_prompt = function() return M.first_prompt_context() end,
          on_create_session_response = function() vim.schedule(function() require("config.agent_threads").refresh() end) end,
          on_response_complete = function()
            vim.schedule(function() require("config.agent_threads").refresh() end)
            for _, path in ipairs(changed_since(M.sent_at or os.time())) do
              M.edited[path] = true -- listed below; not opened one by one (that flipped through every file)
            end
            pcall(require("config.agent_live").task_end)
            vim.schedule(function() vim.cmd("redrawstatus!") end)
            local files = vim.tbl_keys(M.edited)
            if #files < 2 then return end
            table.sort(files)
            local shown = vim.list_slice(files, 1, 12)
            local names = vim.tbl_map(function(f) return "  " .. vim.fn.fnamemodify(f, ":~:.") end, shown)
            if #files > #shown then names[#names + 1] = ("  … and %d more"):format(#files - #shown) end
            -- the list also goes to the quickfix list: ]q and [q step through the changed files
            vim.fn.setqflist({}, "r", { title = "Agent changed", items = vim.tbl_map(function(f) return { filename = f, lnum = 1, text = "changed by the agent" } end, files) })
            vim.notify(#files .. " files changed:\n" .. table.concat(names, "\n") .. "\nReview (󰊢) shows them all · ]q / [q step through", vim.log.levels.INFO, { title = "Agent finished" })
          end,
        },
        diff_preview = { enabled = true, layout = "inline" }, -- proposed edits drawn inside the file
        chat_icons = { user = " ", agent = "󰚩 " },
        message_icons = { thinking = "󰌵", finished = "✔", stopped = "■", error = "✗" },
        diagnostic_icons = { error = "", warn = "", info = "", hint = "󰌵" },
      }
    end,
    config = function(_, opts)
      -- the Claude adapter sends a status message this plugin version does not know; it is harmless
      local Logger = require("agentic.utils.logger")
      local notify = Logger.notify
      Logger.notify = function(msg, ...)
        if type(msg) == "string" and msg:find("Unknown notification method", 1, true) then return end
        return notify(msg, ...)
      end
      require("agentic").setup(opts)
      -- every tool call the agent makes passes through here (start and finish)
      local SM = require("agentic.session_manager")
      for _, name in ipairs({ "_on_tool_call", "_on_tool_call_update" }) do
        local orig = SM[name]
        if type(orig) == "function" and not SM["_lumen" .. name] then
          SM["_lumen" .. name] = true
          SM[name] = function(self, msg, replaying, ...)
            local r = orig(self, msg, replaying, ...)
            if not replaying then
              vim.schedule(function()
                local ok, err = pcall(M.on_tool, msg)
                if not ok then pcall(require("config.agent_live").note, "follow error: " .. tostring(err)) end
              end)
            end
            return r
          end
        end
      end
    end,
    init = function()
      vim.api.nvim_create_autocmd("User", { pattern = "VeryLazy", once = true, callback = function() M.track() end })
      local function paint()
        local set = vim.api.nvim_set_hl
        set(0, "LumenPanel", { bg = "#140d2b", fg = "#f4efff" })
        set(0, "AgenticTitle", { bg = "#140d2b", fg = "#ffc857", bold = true })
        set(0, "AgenticCodeBlockFence", { fg = "#6b4fd8" })
        set(0, "NeoTreeNormal", { bg = "#140d2b" })
        set(0, "NeoTreeNormalNC", { bg = "#140d2b" })
        set(0, "NeoTreeEndOfBuffer", { bg = "#140d2b", fg = "#140d2b" })
        set(0, "NeoTreeWinSeparator", { bg = "#140d2b", fg = "#2d2257" })
        set(0, "WinSeparator", { fg = "#2d2257" })
        set(0, "LumenAgentTitle", { bg = "#140d2b", fg = "#f4efff", bold = true })
        set(0, "LumenAgentDim", { bg = "#140d2b", fg = "#6b5aa8" })
        set(0, "LumenChip", { bg = "#2d2257", fg = "#f4efff" })
        set(0, "LumenChipDim", { bg = "#21183f", fg = "#b9a6ff" })
        set(0, "LumenChipGo", { bg = "#ffc857", fg = "#0d0821", bold = true })
        set(0, "LumenChipStop", { bg = "#ff5d73", fg = "#0d0821", bold = true })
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
      { ",t", function() require("config.agent_threads").toggle() end, desc = "Threads sidebar" },
      { ",W", function()
        require("config.agent_threads").open() -- closes the file tree: one panel on the left
        if not vim.bo.filetype:match("^Agentic") then M.toggle() end
      end, desc = "Layout: threads | code | agent" },
      { ",l", function() require("agentic").select_session() end, desc = "List chats" },
      { ",R", function() require("agentic").restore_session() end, desc = "Restore an old chat" },
      { ",S", function() M.stop() end, desc = "Stop the agent" },
      { ",D", function() require("agentic").add_buffer_diagnostics() end, desc = "Send this file's problems to the chat" },
      { ",w", function()
        require("config.layout").leave_review()
        vim.cmd("Neotree show left")
        if not vim.bo.filetype:match("^Agentic") then M.toggle() end
      end, desc = "Layout: files | code | agent" },
    },
  },
  {
    -- @ (files) and / (commands) in the message box, through blink
    "saghen/blink.cmp",
    optional = true,
    opts = function(_, opts)
      local function clean(_, items)
        for _, item in ipairs(items) do
          if item.labelDetails then item.labelDetails.detail = nil end
        end
        return items
      end
      opts.sources = opts.sources or {}
      opts.sources.per_filetype = opts.sources.per_filetype or {}
      opts.sources.per_filetype.AgenticInput = { "agentic_slash", "agentic_at" }
      opts.sources.providers = opts.sources.providers or {}
      opts.sources.providers.agentic_slash = {
        module = "blink.cmp.sources.complete_func",
        name = "AgenticSlash",
        enabled = function()
          local cursor = vim.api.nvim_win_get_cursor(0)
          if cursor[1] ~= 1 then return false end
          return vim.api.nvim_get_current_line():sub(1, cursor[2]):match("^/[^%s]*$") ~= nil
        end,
        opts = { complete_func = function() return "v:lua.require'agentic.acp.slash_commands'.complete_func" end },
        transform_items = clean,
      }
      opts.sources.providers.agentic_at = {
        module = "blink.cmp.sources.complete_func",
        name = "AgenticAt",
        enabled = function()
          local before = vim.api.nvim_get_current_line():sub(1, vim.api.nvim_win_get_cursor(0)[2])
          return (before:match("^@[^%s]*$") or before:match("[%s]@[^%s]*$")) ~= nil
        end,
        opts = { complete_func = function() return "v:lua.require'agentic.ui.file_picker'.complete_func" end },
        transform_items = clean,
      }
    end,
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
