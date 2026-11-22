return {
  {
    "nvim-lualine/lualine.nvim",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    config = function()
      local lualine = require("lualine")

      local function word_count()
        if vim.bo.filetype == "markdown" then
          local wc = vim.fn.wordcount()
          if wc.visual_words then
            return wc.visual_words .. "/" .. wc.words .. " words"
          end
          return wc.words .. " words"
        end
        return ""
      end

      local function setup_lualine(theme)
        lualine.setup({
          options = {
            theme = theme,
            component_separators = { left = "", right = "" },
            section_separators = { left = "", right = "" },
          },
          sections = {
            lualine_a = { "mode" },
            lualine_b = { "branch", "diff", "diagnostics" },
            lualine_c = { { "filename", path = 1 } },
            lualine_x = { word_count, "filetype" },
            lualine_y = { "progress" },
            lualine_z = { "location" },
          },
        })
      end

      setup_lualine("catppuccin-macchiato")

      vim.api.nvim_create_autocmd("ColorScheme", {
        callback = function()
          local flavor = require("catppuccin").flavour
          local theme = "catppuccin-" .. (flavor or "macchiato")
          setup_lualine(theme)
        end,
      })
    end,
  },
}
