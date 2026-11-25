local wezterm = require 'wezterm'

local config = wezterm.config_builder()

config.font = wezterm.font('Monaspace Xenon')
config.font_size = 18
config.line_height = 1.4
config.color_scheme = 'Catppuccin Macchiato'
config.window_decorations = 'RESIZE'
config.hide_tab_bar_if_only_one_tab = true

return config
