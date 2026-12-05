-- The top line shows ONE file: the one you are in. No row of tabs.
--   ‹  ›        previous / next open file            (also Shift+H / Shift+L, [b / ]b)
--   2/7 ▾       which open file this is; click for the list of open files to jump to
--   ✕           close this file                      (also Space b d)
-- All of it is clickable. It is redrawn only when Neovim redraws the line, so it costs nothing idle.
local M = {}
local api = vim.api
local last -- the last normal file shown (kept while the cursor is in a side panel or terminal)

local function is_file(buf)
  return buf and api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and api.nvim_buf_get_name(buf) ~= ""
end

function M.files()
  local t = {}
  for _, b in ipairs(api.nvim_list_bufs()) do if is_file(b) then t[#t + 1] = b end end
  return t
end

function M.current()
  local cur = api.nvim_get_current_buf()
  if is_file(cur) then last = cur end
  if not is_file(last) then last = M.files()[1] end
  return last
end

-- put a file in the code window (not in a side panel or the terminal)
local function show(buf)
  local win = api.nvim_get_current_win()
  if vim.bo[api.nvim_win_get_buf(win)].buftype ~= "" or vim.wo[win].winfixbuf then
    win = require("config.agent_live").editor_win() or win
  end
  pcall(api.nvim_set_current_win, win)
  pcall(api.nvim_win_set_buf, win, buf)
end

function M.step(n)
  local files, cur = M.files(), M.current()
  if #files < 2 then return end
  local at = 1
  for i, b in ipairs(files) do if b == cur then at = i end end
  show(files[(at - 1 + n) % #files + 1])
end

function M.go(i)
  local b = M.files()[i]
  if b then show(b) end
end

function M.pick()
  local ok = pcall(function() require("snacks").picker.buffers({ current = true }) end)
  if not ok then vim.cmd("ls") end
end

function M.close()
  local buf = M.current()
  if not buf then return end
  if not pcall(function() require("snacks").bufdelete(buf) end) then pcall(vim.cmd, "bdelete " .. buf) end
end

function _G.LumenTabClick(id)
  if id == 1 then M.step(-1) elseif id == 2 then M.step(1) elseif id == 3 then M.pick() elseif id == 4 then M.close()
  elseif id == 5 then require("config.layout").leave_review()
  elseif id == 6 then pcall(vim.cmd, "DiffviewClose")
  elseif id >= 100 then pcall(vim.cmd, (id - 100) .. "tabnext") end
end

local function esc(s) return (s:gsub("%%", "%%%%")) end
local function btn(id, label, hl) return ("%%#%s#%%%d@v:lua.LumenTabClick@ %s %%X"):format(hl, id, label) end

function _G.LumenTabs()
  local layout = require("config.layout")
  if layout.is_review() then -- the Review page: say so, and offer the way back
    return "%#LumenTabFill# %#LumenTabOn#  Review changes %#LumenTabFill# %#LumenTabPath#click a file on the left to see what changed%#LumenTabFill#%="
      .. btn(5, "‹ Back to code", "LumenTabBtn") .. "%#LumenTabFill# " .. btn(6, "✕ Close review", "LumenTabBtn") .. "%#LumenTabFill# "
  end
  local buf = M.current()
  local out = { "%#LumenTabFill# " }
  if buf then
    local path = api.nvim_buf_get_name(buf)
    local name = vim.fn.fnamemodify(path, ":t")
    local icon = ""
    pcall(function() icon = (require("mini.icons").get("file", name)) .. " " end)
    local files, at = M.files(), 1
    for i, b in ipairs(files) do if b == buf then at = i end end
    local errs = #vim.diagnostic.get(buf, { severity = vim.diagnostic.severity.ERROR })
    out[#out + 1] = "%#LumenTabOn# " .. esc(icon .. name) .. (vim.bo[buf].modified and " ●" or "") .. " "
    if errs > 0 then out[#out + 1] = "%#LumenTabErr# " .. errs .. " " end
    out[#out + 1] = btn(4, "✕", "LumenTabDim")
    local dir = vim.fn.fnamemodify(path, ":~:.:h")
    if dir ~= "." then out[#out + 1] = "%#LumenTabPath# %<" .. esc(dir) end
    out[#out + 1] = "%#LumenTabFill#%="
    if #files > 1 then
      out[#out + 1] = btn(1, "‹", "LumenTabBtn") .. "%#LumenTabFill# " .. btn(3, at .. "/" .. #files .. " ▾", "LumenTabBtn") .. "%#LumenTabFill# " .. btn(2, "›", "LumenTabBtn")
    end
  else
    out[#out + 1] = "%#LumenTabPath#no file open%#LumenTabFill#%="
  end
  local pages = vim.fn.tabpagenr("$")
  if pages > 1 then -- Review (Diffview) opens its own page: show the pages so you can click back
    for i, tab in ipairs(api.nvim_list_tabpages()) do
      if tab ~= api.nvim_get_current_tabpage() then
        out[#out + 1] = "%#LumenTabFill# " .. btn(100 + i, layout.is_review(tab) and " Review ›" or ("page " .. i), "LumenTabBtn")
      end
    end
  end
  out[#out + 1] = "%#LumenTabFill# "
  return table.concat(out)
end

function M.setup()
  local function paint()
    local set = api.nvim_set_hl
    set(0, "LumenTabFill", { bg = "NONE" })
    set(0, "LumenTabOn", { fg = "#0d0821", bg = "#ffc857", bold = true })
    set(0, "LumenTabErr", { fg = "#0d0821", bg = "#ff5d73", bold = true })
    set(0, "LumenTabDim", { fg = "#b9a6ff", bg = "#21183f" })
    set(0, "LumenTabBtn", { fg = "#b9a6ff", bg = "#21183f" })
    set(0, "LumenTabPath", { fg = "#6b5aa8", bg = "NONE" })
  end
  paint()
  vim.o.showtabline = 2
  vim.o.tabline = "%{%v:lua.LumenTabs()%}"
  local group = api.nvim_create_augroup("lumen_tabline", { clear = true })
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = paint })
  api.nvim_create_autocmd({ "BufModifiedSet", "DiagnosticChanged", "BufDelete" }, { group = group, callback = function() vim.schedule(function() pcall(vim.cmd, "redrawtabline") end) end })
  -- set after LazyVim's own keys (which load late), so these win
  local function keys()
    local map = function(lhs, fn, desc) vim.keymap.set("n", lhs, fn, { desc = desc, silent = true }) end
    map("<S-h>", function() M.step(-1) end, "Previous file")
    map("<S-l>", function() M.step(1) end, "Next file")
    map("[b", function() M.step(-1) end, "Previous file")
    map("]b", function() M.step(1) end, "Next file")
    map("<leader>bb", M.pick, "Open files (list)")
    for i = 1, 9 do map("<C-" .. i .. ">", function() M.go(i) end, "Go to open file " .. i) end
  end
  api.nvim_create_autocmd("User", { group = group, pattern = "VeryLazy", callback = function() vim.schedule(keys) end })
  keys()
end

return M
