vim.keymap.del("n", "<c-/>")
vim.keymap.del("t", "<c-/>")

-- Ctrl+`  the terminal under the code. Press again to hide it (it keeps running).
vim.keymap.set({ "n", "i", "x", "t" }, "<c-`>", function()
  require("config.panel").toggle()
end, { desc = "Terminal" })

-- Cursor: `workbench.action.navigateLeft` (used by vscode-neovim for <C-w>h) still
-- expects workbench.parts.activitybar; Cursor exposes unifiedsidebar instead.
if vim.g.vscode then
  vim.keymap.set("n", "<C-h>", function()
    require("vscode").call("workbench.files.action.focusFilesExplorer")
  end, { desc = "Focus File Explorer" })
end

-- find files including hidden and git-ignored ones (was a Telescope mapping)
vim.keymap.set("n", "<leader>fh", function()
  Snacks.picker.files({ hidden = true, ignored = true })
end, { desc = "Find hidden files" })
