-- Lumen for Neovim: Catppuccin's engine with the Lumen palette (purple ink, gold,
-- lavender), and a see-through background so kitty's pixel night sky shows behind the code.
local lumen = {
  rosewater = "#fff1b8", flamingo = "#ffa3d8", pink = "#ff7ac6", mauve = "#c4a6ff",
  red = "#ff5d73", maroon = "#ff8a9b", peach = "#ffb86b", yellow = "#ffc857",
  green = "#7cf29a", teal = "#6ef0c8", sky = "#9af0ff", sapphire = "#5ee6ff",
  blue = "#8b9cff", lavender = "#b9a6ff",
  text = "#f4efff", subtext1 = "#dcd3ff", subtext0 = "#cbbfff",
  overlay2 = "#a093d6", overlay1 = "#8a7cc4", overlay0 = "#6b5aa8",
  surface2 = "#3a2d6e", surface1 = "#2d2257", surface0 = "#21183f",
  base = "#140d2b", mantle = "#0f0924", crust = "#0d0821",
}

return {
  -- the other themes stay installed (:colorscheme gruvbox …) but no longer load at start-up
  { "ellisonleao/gruvbox.nvim", lazy = true },
  { "rebelot/kanagawa.nvim", lazy = true },
  { "nyoom-engineering/oxocarbon.nvim", lazy = true },
  { "datsfilipe/vesper.nvim", lazy = true },
  {
    "catppuccin/nvim",
    name = "catppuccin",
    lazy = true,
    priority = 1000,
    opts = {
      flavour = "mocha",
      transparent_background = true,
      float = { transparent = false, solid = true },
      color_overrides = { mocha = lumen },
      styles = { comments = { "italic" }, keywords = { "bold" } },
      custom_highlights = function(c)
        return {
          CursorLine = { bg = c.surface0 },
          CursorLineNr = { fg = c.yellow, bold = true },
          LineNr = { fg = c.overlay0 },
          Visual = { bg = "#3d2a85" },
          Search = { bg = c.yellow, fg = c.crust },
          IncSearch = { bg = c.pink, fg = c.crust },
          CurSearch = { bg = c.pink, fg = c.crust },
          WinSeparator = { fg = c.surface2 },
          FloatBorder = { fg = "#6b4fd8", bg = c.mantle },
          NormalFloat = { bg = c.mantle },
          FloatTitle = { fg = c.yellow, bg = c.mantle, bold = true },
          Pmenu = { bg = c.surface0 },
          PmenuSel = { bg = "#6b4fd8", fg = c.text, bold = true },
          MatchParen = { fg = c.yellow, bold = true },
          Comment = { fg = c.overlay1, italic = true },
          NeoTreeNormal = { bg = "NONE" },
          NeoTreeNormalNC = { bg = "NONE" },
          NeoTreeDirectoryIcon = { fg = c.lavender },
          NeoTreeDirectoryName = { fg = c.lavender },
          NeoTreeRootName = { fg = c.yellow, bold = true },
          SnacksDashboardHeader = { fg = c.yellow },
          SnacksPickerBorder = { fg = "#6b4fd8" },
          TelescopeBorder = { fg = "#6b4fd8" },
          TelescopeSelection = { bg = c.surface1, bold = true },
          BufferLineIndicatorSelected = { fg = c.yellow },
        }
      end,
      integrations = {
        cmp = true, blink_cmp = true, gitsigns = true, neotree = true, treesitter = true,
        telescope = true, notify = true, mini = true, snacks = true, which_key = true,
        harpoon = true, mason = true, noice = true, dap = true, flash = false,
        native_lsp = { enabled = true, underlines = { errors = { "undercurl" }, warnings = { "undercurl" } } },
      },
    },
  },
  {
    "LazyVim/LazyVim",
    -- "catppuccin-mocha", not "catppuccin": Neovim 0.12 ships a built-in colors/catppuccin.vim
    -- that wins over the plugin and ignores every option above.
    opts = { colorscheme = "catppuccin-mocha" },
  },
}
