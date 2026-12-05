-- Keeps the screen to a few panes:
--   * the left side holds ONE panel at a time: Files or Threads. Opening one closes the other.
--   * the Review page (Diffview) holds only the list of changes and the two versions of a file.
--     Files, Threads and the Agent panel belong to the code page: asking for one of them while
--     in Review takes you back to the code page first, and any that got into Review are closed.
local M = {}
local api = vim.api

local function fts(tab)
  local t = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab or 0)) do
    if api.nvim_win_get_config(win).relative == "" then t[win] = vim.bo[api.nvim_win_get_buf(win)].filetype end
  end
  return t
end

function M.is_review(tab)
  if tab and not api.nvim_tabpage_is_valid(tab) then return false end
  for _, ft in pairs(fts(tab)) do if ft:match("^Diffview") then return true end end
  return false
end

function M.code_tab()
  for _, tab in ipairs(api.nvim_list_tabpages()) do if not M.is_review(tab) then return tab end end
end

function M.review_tab()
  for _, tab in ipairs(api.nvim_list_tabpages()) do if M.is_review(tab) then return tab end end
end

-- in Review? go back to the code page (the review stays open in its own page)
function M.leave_review()
  if not M.is_review() then return false end
  local tab = M.code_tab()
  if tab then api.nvim_set_current_tabpage(tab) end
  return true
end

-- one panel on the left: `keep` is "files" or "threads"
function M.left(keep)
  if keep == "threads" then pcall(vim.cmd, "Neotree close") else pcall(function() require("config.agent_threads").close() end) end
end

-- Review holds only the review: close side panels that ended up in it
function M.tidy_review()
  if not M.is_review() then return end
  local agent = false
  for win, ft in pairs(fts()) do
    if ft == "lumen_threads" then pcall(api.nvim_win_close, win, true)
    elseif ft:match("^Agentic") then agent = true end
  end
  for _, ft in pairs(fts()) do if ft == "neo-tree" then pcall(vim.cmd, "Neotree close") break end end
  if agent then pcall(function() require("agentic").close() end) end
  vim.cmd("wincmd =")
end

-- the Review button: open the review, go to it if it is already open, close it if you are in it
function M.review()
  if M.is_review() then return pcall(vim.cmd, "DiffviewClose") end
  local tab = M.review_tab()
  if tab then return api.nvim_set_current_tabpage(tab) end
  vim.cmd("DiffviewOpen")
end

function M.files()
  M.leave_review()
  M.left("files")
  vim.cmd("Neotree toggle left")
end

function M.setup()
  local group = api.nvim_create_augroup("lumen_layout", { clear = true })
  local busy = false
  api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, { group = group, callback = function(ev)
    if vim.bo[ev.buf].filetype ~= "neo-tree" or busy then return end
    vim.schedule(function()
      if busy then return end
      busy = true
      if M.is_review() then -- the file tree was asked for inside Review: show it on the code page instead
        pcall(vim.cmd, "Neotree close")
        M.leave_review()
        pcall(function() require("config.agent_threads").close() end)
        pcall(vim.cmd, "Neotree show left")
      else
        M.left("files")
      end
      busy = false
    end)
  end })
  api.nvim_create_autocmd("TabEnter", { group = group, callback = function() vim.schedule(M.tidy_review) end })
  api.nvim_create_autocmd("User", { group = group, pattern = { "DiffviewViewOpened", "DiffviewViewEnter" }, callback = function() vim.schedule(M.tidy_review) end })
end

return M
