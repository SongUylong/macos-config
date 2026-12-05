vim.keymap.del("n", "<c-/>")
vim.keymap.del("t", "<c-/>")

vim.keymap.set("n", "<c-`>", function()
  Snacks.terminal(nil, { cwd = LazyVim.root() })
end, { desc = "Terminal (Root Dir)" })
vim.keymap.set("t", "<C-`>", "<cmd>close<cr>", { desc = "Hide Terminal" })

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
