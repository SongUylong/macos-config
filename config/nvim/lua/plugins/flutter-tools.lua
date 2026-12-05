return {
  "nvim-flutter/flutter-tools.nvim",
  ft = "dart", -- only when a Dart file is opened (it used to load on every start)
  dependencies = { "nvim-lua/plenary.nvim" },
  opts = {},
  keys = {
    { "<leader>tf", "<cmd>FlutterRun<cr>", desc = "Flutter run" },
    { "<leader>tF", "<cmd>FlutterDevices<cr>", desc = "Flutter devices" },
    { "<leader>tr", "<cmd>FlutterReload<cr>", desc = "Flutter hot reload" },
    { "<leader>tq", "<cmd>FlutterQuit<cr>", desc = "Flutter quit" },
  },
}
