-- Shared helpers for no-neck-pain's side margins, used by the margin,
-- status bar (lualine) and command line colours.
local M = {}

-- Light grey with the light theme (latte); the plain background with the
-- dark one (macchiato), where grey would glare.
function M.color()
  local flavour = vim.o.background == "light" and "latte" or "macchiato"
  local palette = require("catppuccin.palettes").get_palette(flavour)
  return flavour == "latte" and palette.crust or palette.base
end

function M.enabled()
  local state = _G.NoNeckPain and _G.NoNeckPain.state
  return state ~= nil and state.enabled == true
end

-- Page-coloured gap between the text and each margin, in columns.
-- Left: blank columns inside the text window (see config/prose.lua).
-- Right: Neovim can't pad the right of a window (text wraps at its edge), so
-- the gap is the split line cell plus the first columns of the right margin
-- window, all drawn in the page colour (MarginGap).
M.PADDING = 4

-- Right margin window's left edge: PADDING minus the split line cell
M.right_statuscolumn = "%#MarginGap#" .. string.rep(" ", M.PADDING - 1)

function M.set_highlights()
  local page = vim.api.nvim_get_hl(0, { name = "Normal", link = false }).bg
  vim.api.nvim_set_hl(0, "MarginGap", { fg = page, bg = page })
end

vim.api.nvim_create_autocmd("ColorScheme", { callback = M.set_highlights })

return M
