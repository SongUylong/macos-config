local wezterm = require("wezterm")
local config = wezterm.config_builder()
local act = wezterm.action

-- ── macOS settings ────────────────────────────────────────────────────────────
config.window_decorations = "RESIZE"
config.font_size = 16
-- Important for Alt/Meta keys in tmux on macOS
config.send_composed_key_when_left_alt_is_pressed = false

-- ── Performance ───────────────────────────────────────────────────────────────
config.max_fps = 144
config.animation_fps = 144
config.status_update_interval = 1000

-- ── General ───────────────────────────────────────────────────────────────────
config.enable_tab_bar = true
config.window_close_confirmation = "AlwaysPrompt"
config.harfbuzz_features = { "calt=0", "clig=0", "liga=0" }
config.freetype_load_target = "Light"
config.freetype_render_target = "Light"
config.scrollback_lines = 3000
config.font_shaper = "Harfbuzz"
config.use_ime = false

-- ── Lumen look (same palette as kitty/lumen.conf and the Fedora desktop) ──────
local lumen = {
	ink = "#0d0821",
	bg = "#140d2b",
	panel = "#2d2257",
	border = "#3a2d6e",
	text = "#f4efff",
	dim = "#cbbfff",
	violet = "#6b4fd8",
	gold = "#ffc857",
	cyan = "#5ee6ff",
}
config.font = wezterm.font_with_fallback({ "CaskaydiaCove Nerd Font Mono", "Khmer Terminal Code" })
config.window_background_opacity = 0.85
config.window_padding = { left = 14, right = 14, top = 12, bottom = 12 }
config.default_cursor_style = "BlinkingBlock"
config.quote_dropped_files = "Posix"
config.colors = {
	foreground = lumen.text,
	background = lumen.bg,
	cursor_bg = lumen.gold,
	cursor_border = lumen.gold,
	cursor_fg = lumen.bg,
	selection_bg = lumen.violet,
	selection_fg = "#ffffff",
	split = lumen.border,
	visual_bell = lumen.violet,
	ansi = { "#2d2257", "#ff5d73", "#7cf29a", "#ffc857", "#8b7cff", "#ff7ac6", "#5ee6ff", "#cbbfff" },
	brights = { "#6b5aa8", "#ff8a9b", "#a6f7b9", "#ffe08f", "#b9a6ff", "#ffa3d8", "#9af0ff", "#f4efff" },
	tab_bar = {
		background = lumen.ink,
		inactive_tab_edge = lumen.ink,
		active_tab = { bg_color = lumen.gold, fg_color = lumen.ink, intensity = "Bold" },
		inactive_tab = { bg_color = lumen.panel, fg_color = lumen.dim },
		inactive_tab_hover = { bg_color = lumen.border, fg_color = lumen.text },
		new_tab = { bg_color = lumen.ink, fg_color = lumen.dim },
		new_tab_hover = { bg_color = lumen.panel, fg_color = lumen.gold },
	},
}
config.window_frame = { active_titlebar_bg = lumen.ink, inactive_titlebar_bg = lumen.ink }

config.inactive_pane_hsb = {
	saturation = 0.9,
	brightness = 0.8,
}

-- ── Tab bar ───────────────────────────────────────────────────────────────────
config.tab_bar_at_bottom = true
config.use_fancy_tab_bar = false
config.tab_max_width = 22

-- Per-tab title as on Fedora: dot + index + truncated title (gold active tab).
wezterm.on("format-tab-title", function(tab, tabs, panes, conf, hover, max_width)
	local is_active = tab.is_active
	local title = tab.active_pane.title or ""
	if #title > max_width then
		title = title:sub(1, math.max(1, max_width - 3)) .. "…"
	end
	local dot = is_active and "●" or "○"
	return wezterm.format({
		{ Attribute = { Intensity = is_active and "Bold" or "Normal" } },
		{ Text = "  " .. dot .. "  " .. (tab.tab_index + 1) .. "  " .. title .. "  " },
	})
end)

-- ── Status bar ────────────────────────────────────────────────────────────────
local last_update = 0
local update_interval = 1

wezterm.on("update-status", function(window, pane)
	local now = os.time()
	if now - last_update < update_interval and not window:leader_is_active() then
		return
	end
	last_update = now

	local left_cells = {}
	local right_cells = {}
	local palette = window:effective_config().resolved_palette
	local workspace = window:active_workspace()
	local leader_icon = "🌙"

	if window:leader_is_active() then
		table.insert(left_cells, { Foreground = { Color = palette.ansi[4] } })
		table.insert(left_cells, { Text = " " .. leader_icon .. " " })
	else
		table.insert(left_cells, { Foreground = { Color = palette.ansi[6] } })
		table.insert(left_cells, { Text = " " .. wezterm.nerdfonts.fa_briefcase .. " " .. workspace .. " " })
	end

	local tab = pane:tab()
	if tab then
		for _, p in ipairs(tab:panes_with_info()) do
			if p.is_active and p.is_zoomed then
				table.insert(left_cells, { Foreground = { Color = palette.ansi[4] } })
				table.insert(left_cells, { Text = wezterm.nerdfonts.md_fullscreen .. " zoom " })
			end
		end
	end

	window:set_left_status(wezterm.format(left_cells))

	local cwd = pane:get_current_working_dir()
	if cwd then
		cwd = cwd.file_path:gsub(os.getenv("HOME"), "~")
		local basename = cwd:match("([^/]+)/?$") or cwd
		table.insert(right_cells, { Foreground = { Color = palette.ansi[7] } })
		table.insert(right_cells, { Text = basename .. " " })
		table.insert(right_cells, { Foreground = { Color = palette.brights[1] } })
		table.insert(right_cells, { Text = wezterm.nerdfonts.fa_long_arrow_left .. " " .. wezterm.nerdfonts.oct_file_directory .. " " })
	end

	local time = wezterm.time.now():format("%I:%M")
	table.insert(right_cells, { Foreground = { Color = palette.ansi[5] } })
	table.insert(right_cells, { Text = time .. " " })
	table.insert(right_cells, { Foreground = { Color = palette.brights[1] } })
	table.insert(right_cells, { Text = wezterm.nerdfonts.fa_long_arrow_left .. " " .. wezterm.nerdfonts.fa_clock .. " " })

	window:set_right_status(wezterm.format(right_cells))
end)

-- ── Keys ──────────────────────────────────────────────────────────────────────
config.disable_default_mouse_bindings = false

config.keys = {
	{ key = "n", mods = "SUPER", action = act.ActivateCopyMode },
	{ key = "t", mods = "SUPER", action = act.SpawnTab("CurrentPaneDomain") },
	{ key = "x", mods = "SUPER", action = act.CloseCurrentTab({ confirm = false }) },
	-- Block Alt+e (used by AeroSpace)
	{ key = "e", mods = "ALT", action = "Nop" },
}

config.mouse_bindings = {
	{
		event = { Up = { streak = 1, button = "Left" } },
		mods = "CTRL",
		action = wezterm.action.OpenLinkAtMouseCursor,
	},
}

-- Tab number shortcuts (ALT+1..9)
for i = 1, 9 do
	table.insert(config.keys, { key = tostring(i), mods = "ALT", action = act.ActivateTab(i - 1) })
end

-- ── Utils ─────────────────────────────────────────────────────────────────────
wezterm.on("close-all-other-panes", function(window, pane)
	local tab = pane:tab()
	for _, p in ipairs(tab:panes()) do
		if p:pane_id() ~= pane:pane_id() then
			p:activate()
			window:perform_action(act.CloseCurrentPane({ confirm = false }), p)
		end
	end
end)

return config
