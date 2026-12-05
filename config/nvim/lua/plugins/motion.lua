-- Lumen motion: short, eased animations (kept under ~150 ms so nothing feels slow).
return {
  {
    "folke/snacks.nvim",
    opts = {
      animate = { duration = 12, easing = "outQuad", fps = 60 },
      scroll = { enabled = true, animate = { duration = { step = 12, total = 140 }, easing = "outQuad" } },
      indent = { enabled = true, animate = { enabled = true, duration = { step = 14, total = 220 } }, scope = { enabled = true } },
      dim = { animate = { enabled = true, duration = { step = 12, total = 160 } } },
      notifier = { style = "fancy" },
    },
  },
}
