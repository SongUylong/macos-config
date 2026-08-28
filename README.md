# 🍎 macOS Development Environment & Configs

A curated, modular dotfiles repository tailored for macOS power users, featuring window tiling, Neovim IDE setup, terminal multiplexing, and shell customizations.

---

## 🧰 Included Configurations

- 🪟 **AeroSpace (`aerospace/.aerospace.toml`):** i3-like tiling window manager for macOS.
- ⚡ **Neovim (`nvim/`):** Lua-configured IDE with LSP, Treesitter, Lazy.nvim, and custom keybindings (`lua/uylong/core/keymaps.lua`).
- 🐚 **Shell & CLI:** Zsh plugins, aliases, and terminal utilities.
- 🎨 **Aesthetic Themes:** Consistent dark themes across editor and terminal.

---

## 📁 Directory Structure

```
├── aerospace/
│   └── .aerospace.toml         # AeroSpace tiling WM configuration
├── backup/
│   └── nvim/                   # Complete Lazy.nvim Lua configuration
│       ├── init.lua
│       ├── lazy-lock.json
│       └── lua/uylong/
│           ├── core/           # Options, keymaps, autocommands
│           └── plugins/        # LSP, CMP, formatting, telescope
└── README.md
```

---

## 🚀 Quick Setup

```bash
# Clone the repository
git clone https://github.com/SongUylong/macos-config.git ~/macos-config

# Link AeroSpace config
mkdir -p ~/.config/aerospace
ln -sf ~/macos-config/aerospace/.aerospace.toml ~/.config/aerospace/aerospace.toml

# Link Neovim config
mkdir -p ~/.config/nvim
ln -sf ~/macos-config/backup/nvim/.config/nvim/* ~/.config/nvim/
```

---

## 👤 Author

**Song Uylong** ([@SongUylong](https://github.com/SongUylong))
