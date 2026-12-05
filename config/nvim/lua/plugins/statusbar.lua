-- The bottom bar, laid out like Zed's: small clickable icons on the left that open panels,
-- then on the right the mode pill, cursor position, language and more panel icons.
--   left:   threads · files · branch (click: review changes) · search · problems (click: list)
--   right:  MODE · line:col · language · terminal · agent
local c = {
  ink = "#0d0821", panel = "#140d2b", chip = "#21183f", line = "#2d2257",
  dim = "#6b5aa8", lav = "#b9a6ff", text = "#f4efff",
  gold = "#ffc857", cyan = "#5ee6ff", green = "#7cf29a", pink = "#ff7ac6", red = "#ff5d73",
}

local function icon(glyph, action, opts)
  return vim.tbl_extend("force", {
    function() return glyph end,
    color = { fg = c.lav, bg = c.panel },
    padding = { left = 1, right = 1 },
    on_click = function() vim.schedule(action) end,
  }, opts or {})
end

local function is_open(ft)
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.bo[vim.api.nvim_win_get_buf(win)].filetype:match(ft) then return true end
  end
  return false
end

local function lit(ft) -- an icon is gold while its panel is open, as in Zed
  return function() return { fg = is_open(ft) and c.gold or c.lav, bg = c.panel } end
end

return {
  {
    "nvim-lualine/lualine.nvim",
    opts = function(_, opts)
      local flat = { fg = c.lav, bg = c.panel }
      local mode_colour = { n = c.cyan, i = c.green, v = c.pink, V = c.pink, ["\22"] = c.pink, c = c.gold, R = c.red, t = c.green }
      opts.options = vim.tbl_deep_extend("force", opts.options or {}, {
        globalstatus = true,
        section_separators = "",
        component_separators = "",
        theme = {
          normal = { a = flat, b = flat, c = flat, x = flat, y = flat, z = flat },
          inactive = { a = flat, b = flat, c = flat },
        },
      })
      opts.sections = {
        lualine_a = {
          icon("󰙀", function() require("config.agent_threads").toggle() end, { color = lit("^lumen_threads$") }),
          icon("󰉋", function() require("config.layout").files() end, { color = lit("^neo%-tree$") }),
        },
        lualine_b = {
          { "branch", icon = "󰘬", color = { fg = c.lav, bg = c.panel },
            on_click = function() vim.schedule(function() require("config.layout").review() end) end },
          { "diff", colored = true, symbols = { added = "+", modified = "~", removed = "-" },
            diff_color = { added = { fg = c.green }, modified = { fg = c.gold }, removed = { fg = c.red } },
            color = { bg = c.panel } },
        },
        lualine_c = {
          icon("󰍉", function() Snacks.picker.grep() end),
          { "diagnostics", symbols = { error = " ", warn = " ", info = " ", hint = "󰌵 " }, color = { bg = c.panel },
            on_click = function() vim.schedule(function() vim.cmd("Trouble diagnostics toggle") end) end },
        },
        lualine_x = {
          { function() return vim.fn.mode():sub(1, 1) == "t" and "TERMINAL" or require("lualine.utils.mode").get_mode() end,
            color = function() return { fg = c.ink, bg = mode_colour[vim.fn.mode():sub(1, 1)] or c.cyan, gui = "bold" } end,
            padding = { left = 1, right = 1 } },
          { function() return vim.fn.line(".") .. ":" .. vim.fn.virtcol(".") end, color = { fg = c.text, bg = c.panel } },
        },
        lualine_y = {
          { function()
              local ft = vim.bo.filetype
              if ft == "" or ft:match("^Agentic") or ft == "lumen_threads" or ft == "neo-tree" then return "" end
              local names = { typescript = "TypeScript", typescriptreact = "TSX", javascript = "JavaScript", javascriptreact = "JSX",
                lua = "Lua", python = "Python", markdown = "Markdown", json = "JSON", sh = "Shell", yaml = "YAML", html = "HTML", css = "CSS" }
              return names[ft] or (ft:sub(1, 1):upper() .. ft:sub(2))
            end, color = { fg = c.text, bg = c.panel } },
        },
        lualine_z = {
          icon("󰆍", function() require("config.panel").toggle() end, { color = lit("^snacks_terminal$") }),
          icon("✦", function() LumenAgent.toggle() end, { color = lit("^Agentic") }),
        },
      }
      return opts
    end,
  },
}
