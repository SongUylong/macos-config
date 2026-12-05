-- The tab line: files stay in the order they were opened, left to right, and the file you are
-- in is drawn as a solid gold tab so it is easy to find.
--   [b / ]b  previous / next tab        [B / ]B  move this tab left / right
local used = {} -- buffer -> when it was last viewed or changed
local tick = 0

local function touch(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then return end
  tick = tick + 1
  used[buf] = tick
end

local c = { ink = "#0d0821", gold = "#ffc857", panel = "#140d2b", chip = "#21183f", dim = "#6b5aa8", lav = "#b9a6ff", red = "#ff5d73", pink = "#ff7ac6" }

return {
  {
    "akinsho/bufferline.nvim",
    init = function()
      local group = vim.api.nvim_create_augroup("lumen_recent_tabs", { clear = true })
      -- viewed: you (or the agent's follow) brought the file into a window
      vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, { group = group, callback = function(ev) touch(ev.buf) end })
      -- changed: saved by you, or rewritten on disk by an agent
      vim.api.nvim_create_autocmd({ "BufWritePost", "FileChangedShellPost" }, { group = group, callback = function(ev)
        touch(ev.buf)
        vim.schedule(function() pcall(vim.cmd, "redrawtabline") end)
      end })
      vim.api.nvim_create_autocmd("BufWipeout", { group = group, callback = function(ev) used[ev.buf] = nil end })
    end,
    opts = function(_, opts)
      opts.options = opts.options or {}
      -- Fixed order, left to right in the order files were opened: a new file is added on the
      -- right and tabs never jump around. (Sorting by most recent moved a tab each time it was
      -- clicked.) To go back to recent-first, use the commented function instead.
      opts.options.sort_by = "id"
      -- opts.options.sort_by = function(a, b)
      --   local ua, ub = used[a.id] or 0, used[b.id] or 0
      --   if ua ~= ub then return ua > ub end
      --   return a.id > b.id
      -- end
      opts.options.indicator = { style = "none" }
      opts.options.separator_style = { "", "" }
      opts.options.show_buffer_close_icons = true
      opts.options.modified_icon = "●"

      local sel = { fg = c.ink, bg = c.gold, bold = true, italic = false }
      local idle = { fg = c.dim, bg = "NONE", italic = false }
      local seen = { fg = c.lav, bg = "NONE", italic = false } -- shown in another window
      local mine = {
        fill = { bg = "NONE" },
        background = idle, buffer_visible = seen, buffer_selected = sel,
        close_button = idle, close_button_visible = seen, close_button_selected = { fg = c.ink, bg = c.gold },
        modified = { fg = c.pink, bg = "NONE" }, modified_visible = { fg = c.pink, bg = "NONE" }, modified_selected = { fg = c.ink, bg = c.gold },
        duplicate = idle, duplicate_visible = seen, duplicate_selected = { fg = c.ink, bg = c.gold, italic = false },
        separator = { fg = c.panel, bg = "NONE" }, separator_visible = { fg = c.panel, bg = "NONE" }, separator_selected = { fg = c.gold, bg = c.gold },
        indicator_selected = { fg = c.gold, bg = c.gold },
        numbers_selected = sel,
        diagnostic_selected = sel,
        error = { fg = c.red, bg = "NONE" }, error_visible = { fg = c.red, bg = "NONE" }, error_selected = sel,
        error_diagnostic = { fg = c.red, bg = "NONE" }, error_diagnostic_visible = { fg = c.red, bg = "NONE" }, error_diagnostic_selected = { fg = "#8a1228", bg = c.gold, bold = true },
        warning = { fg = c.gold, bg = "NONE" }, warning_visible = { fg = c.gold, bg = "NONE" }, warning_selected = sel,
        warning_diagnostic = { fg = c.gold, bg = "NONE" }, warning_diagnostic_visible = { fg = c.gold, bg = "NONE" }, warning_diagnostic_selected = { fg = c.ink, bg = c.gold, bold = true },
        info_selected = sel, info_diagnostic_selected = sel, hint_selected = sel, hint_diagnostic_selected = sel,
        trunc_marker = { fg = c.dim, bg = "NONE" },
      }
      -- the theme may already supply these as a table or as a function of bufferline's defaults
      local theme = opts.highlights
      opts.highlights = function(defaults)
        local from_theme = type(theme) == "function" and theme(defaults) or theme or {}
        return vim.tbl_extend("force", from_theme, mine)
      end
      return opts
    end,
  },
}
