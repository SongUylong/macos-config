local M = {}
local api = vim.api
local ns = api.nvim_create_namespace("agent_sidebar")

function M.open()
  local existing = vim.t.agent_sidebar
  if existing and api.nvim_win_is_valid(existing) then
    api.nvim_set_current_win(existing)
    return
  end
  local editor = api.nvim_get_current_win()
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local win = api.nvim_open_win(buf, false, {
    split = "right", win = editor, width = math.min(42, math.max(25, math.floor(vim.o.columns * 0.35))),
  })
  vim.t.agent_sidebar = win
  vim.bo[buf].filetype = "agent_sidebar"
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].wrap = false
  vim.wo[win].winfixbuf = true -- files can never open inside the sidebar
  vim.wo[win].winfixwidth = true
  vim.wo[win].winbar = "%#Title#  ✦  Agent workspace%*"
  local provider = vim.t.agent_provider or "Codex"
  local mode = "Review"
  local function paint()
    local lines = {
      "", "  AGENT", "    Codex", "    Claude", "", "  EDIT MODE",
      "    Review edits", "    Full auto", "", "  Open chat  →", "  Fix diagnostics  →",
      "", "  Close sidebar",
    }
    local selected = { provider == "Codex" and 3 or 4, mode == "Review" and 7 or 8 }
    for _, n in ipairs(selected) do lines[n] = "  ● " .. lines[n]:sub(5) end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    local groups = { [2]="Comment", [6]="Comment", [10]="Title", [11]="Function", [13]="Comment" }
    for _, n in ipairs(selected) do groups[n] = "DiagnosticOk" end
    for n, hl in pairs(groups) do
      api.nvim_buf_set_extmark(buf, ns, n-1, 0, { end_col = #lines[n], hl_group = hl })
    end
  end
  local function activate(n)
    if n == 3 or n == 4 then
      provider = n == 3 and "Codex" or "Claude"
      vim.t.agent_provider = provider
    elseif n == 7 or n == 8 then
      mode = n == 7 and "Review" or "Auto"
    elseif n == 10 or n == 11 or n == 13 then
      api.nvim_win_close(win, false)
      if api.nvim_win_is_valid(editor) then api.nvim_set_current_win(editor) end
      if n == 13 then return end
      local name = provider == "Codex" and "codex" or "claude_review"
      if mode == "Auto" then name = provider:lower() .. "_auto" end
      local cli = require("sidekick.cli")
      if n == 11 then
        if #vim.diagnostic.get(0) == 0 then vim.notify("No diagnostics in this file"); return end
        cli.send({ name = name, prompt = "diagnostics", focus = true })
      else
        if name == "claude_review" then
          vim.cmd("ClaudeCode") -- IDE link: edits appear inside the file with Accept / Discard
        else
          cli.show({ name = name, focus = true })
        end
      end
      return
    end
    paint()
  end
  vim.keymap.set("n", "<LeftMouse>", function()
    local mouse = vim.fn.getmousepos()
    if mouse.winid == win then activate(mouse.line) end
  end, { buffer = buf })
  vim.keymap.set("n", "<CR>", function() activate(api.nvim_win_get_cursor(win)[1]) end, { buffer = buf })
  vim.keymap.set("n", "q", function() activate(13) end, { buffer = buf })
  paint()
end

return M
