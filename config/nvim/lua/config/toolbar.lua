-- The header above every code window, as in Zed: the file's path as breadcrumbs on the left
-- and small clickable icons on the right:
--   previous change · next change · preview · undo · fix problems · review all changes · Agent
local M = {}

local function in_clicked_window(fn)
  return function()
    local win = vim.fn.getmousepos().winid
    if win ~= 0 and vim.api.nvim_win_is_valid(win) then pcall(vim.api.nvim_set_current_win, win) end
    vim.cmd("stopinsert")
    local ok, err = pcall(fn)
    if not ok then vim.notify(tostring(err), vim.log.levels.WARN, { title = "Toolbar" }) end
  end
end

local function gs(name, ...)
  local args = { ... }
  return function() require("gitsigns")[name](unpack(args)) end
end

-- id -> { label, highlight, action }
local buttons = {
  { "✦ Agent", "LumenBtn", function() LumenAgent.toggle() end },
  { "󰚩 Claude", "LumenBtn", function() LumenAgent.chat("claude-agent-acp") end },
  { "󱙺 Codex", "LumenBtn", function() LumenAgent.chat("codex-acp") end },
  { "󰁨 Fix problems", "LumenBtn", function()
      if #vim.diagnostic.get(0) == 0 then return vim.notify("No problems in this file") end
      if LumenAgent.ready("claude-agent-acp") then require("agentic").add_buffer_diagnostics() end
    end },
  { "↑", "LumenBtnDim", gs("nav_hunk", "prev") },
  { "↓", "LumenBtnDim", gs("nav_hunk", "next") },
  { "󰈈 Preview", "LumenBtnDim", gs("preview_hunk_inline") },
  { "󰕌 Undo", "LumenBtnDim", gs("reset_hunk") },
  { "󰊢 Review", "LumenBtn", function()
      if next(require("diffview.lib").views) == nil then vim.cmd("DiffviewOpen") else vim.cmd("DiffviewClose") end
    end },
  { "✓ Accept", "LumenBtnGo", function() vim.cmd("ClaudeCodeDiffAccept") end },
  { "✗ Discard", "LumenBtnNo", function() vim.cmd("ClaudeCodeDiffDeny") end },
}
local ACCEPT, DISCARD = 10, 11

function _G.LumenClick(id)
  local b = buttons[id]
  if b then in_clicked_window(b[3])() end
end

local function btn(id, icon_only)
  local b = buttons[id]
  local label = icon_only and (b[1]:match("^(%S+)%s") or b[1]) or b[1]
  return ("%%#%s#%%%d@v:lua.LumenClick@ %s %%X%%#LumenBar# "):format(b[2], id, label)
end

function _G.LumenBar()
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_win_get_buf(win)
  local out = { "%#LumenBar# " }
  if vim.b[buf].claudecode_diff_tab_name or vim.b[buf].claudecode_inline_diff then
    out[#out + 1] = "%#LumenBarTitle#󰚩 Claude proposes an edit  %#LumenBar#"
    out[#out + 1] = btn(ACCEPT) .. btn(DISCARD) .. "%="
    return table.concat(out)
  end
  -- Zed's editor header: where you are on the left, small icon buttons on the right.
  local w = vim.api.nvim_win_get_width(win)
  local name = vim.api.nvim_buf_get_name(buf)
  local crumb = name == "" and "[new file]" or vim.fn.fnamemodify(name, ":~:.")
  local dir, file = crumb:match("^(.*)/([^/]+)$")
  local room = math.max(10, w - 34)
  if dir and #crumb > room then dir = "…" .. dir:sub(-math.max(1, room - #file - 2)) end
  local esc = function(t) return (t:gsub("%%", "%%%%")) end
  out[#out + 1] = "%<"
  if dir then out[#out + 1] = "%#LumenCrumbDim#" .. esc(dir):gsub("/", " › ") .. " › " end
  out[#out + 1] = "%#LumenCrumb#" .. esc(file or crumb) .. (vim.bo[buf].modified and " ●" or "") .. "%#LumenBar#%="
  if w >= 60 then for id = 5, 8 do out[#out + 1] = btn(id, true) end end
  out[#out + 1] = btn(4, true) .. btn(9, true) .. btn(1, w < 80)
  return table.concat(out)
end

local function paint()
  local set = vim.api.nvim_set_hl
  set(0, "LumenBar", { bg = "NONE", fg = "#6b5aa8" })
  set(0, "LumenBarTitle", { bg = "NONE", fg = "#ffc857", bold = true })
  set(0, "LumenBtn", { bg = "#2d2257", fg = "#f4efff" })
  set(0, "LumenCrumb", { bg = "NONE", fg = "#f4efff", bold = true })
  set(0, "LumenCrumbDim", { bg = "NONE", fg = "#6b5aa8" })
  set(0, "LumenBtnDim", { bg = "#21183f", fg = "#b9a6ff" })
  set(0, "LumenBtnGo", { bg = "#7cf29a", fg = "#0d0821", bold = true })
  set(0, "LumenBtnNo", { bg = "#ff5d73", fg = "#0d0821", bold = true })
end

local function wants_bar(win)
  if vim.api.nvim_win_get_config(win).relative ~= "" then return false end
  if vim.wo[win].winfixbuf then return false end
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.b[buf].claudecode_diff_tab_name or vim.b[buf].claudecode_inline_diff then return true end
  return vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "snacks_dashboard"
    and not vim.wo[win].diff
end

function M.refresh()
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local mine = vim.wo[win].winbar:find("LumenBar", 1, true) ~= nil
    if wants_bar(win) then
      if not mine then vim.wo[win].winbar = "%{%v:lua.LumenBar()%}" end
    elseif mine then
      vim.wo[win].winbar = ""
    end
  end
end

function M.setup()
  vim.api.nvim_create_user_command("Agent", function() require("config.agent_sidebar").open() end, {})
  -- The Agents sidebar opens from its button (or :Agent). It used to open at every start,
  -- which took a third of the screen and could end up holding a second copy of your file.
  vim.schedule(M.refresh)
  vim.opt.mouse = "a"
  vim.opt.mousemoveevent = false
  paint()
  local group = vim.api.nvim_create_augroup("lumen_toolbar", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = paint })
  vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "FileType", "TermOpen" }, {
    group = group,
    callback = function() vim.schedule(M.refresh) end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = { "ClaudeCodeDiffOpened", "ClaudeCodeDiffClosed" },
    callback = function() vim.schedule(function() M.refresh() vim.cmd("redrawstatus!") end) end,
  })
end

return M
