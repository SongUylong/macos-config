--Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here
--
-- Performance & Latency optimizations
vim.g.snacks_animate = true -- smooth scrolling, animated indent guides and window resizes
vim.opt.expandtab = true
vim.opt.swapfile = false
vim.opt.ttimeoutlen = 0
vim.opt.timeoutlen = 300
vim.opt.updatetime = 200

-- Lumen look: rounded-free pixel borders, a quiet command line, smooth scrolling off (battery)
vim.opt.winborder = "single"
vim.opt.pumblend = 0
vim.opt.cursorline = true
vim.opt.scrolloff = 6
vim.opt.fillchars = { eob = " ", fold = " ", diff = "╱" }
vim.opt.shortmess:append("I")
-- skip providers nobody uses here (each costs start-up time when probed)
vim.g.loaded_perl_provider = 0
vim.g.loaded_ruby_provider = 0
