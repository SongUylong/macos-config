-- Lumen motion: quick, eased animations at the display's 60 fps. Everything finishes in
-- about a tenth of a second, and holding a scroll key switches to an even faster glide so
-- there is no pause between repeats.
return {
  {
    "folke/snacks.nvim",
    opts = {
      animate = { duration = 8, easing = "outCubic", fps = 60 },
      scroll = {
        enabled = true,
        animate = { duration = { step = 8, total = 100 }, easing = "outCubic" },
        animate_repeat = { delay = 50, duration = { step = 4, total = 40 }, easing = "linear" },
      },
      indent = { enabled = true, animate = { enabled = true, duration = { step = 8, total = 120 } }, scope = { enabled = true } },
      dim = { animate = { enabled = true, duration = { step = 8, total = 100 } } },
      notifier = { style = "fancy" },
    },
  },
}
