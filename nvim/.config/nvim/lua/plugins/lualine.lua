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

      -- Running writing session (config/writing.lua): "✎ 0:23 +412", ⏸ while paused
      local function writing_session()
        local ok, writing = pcall(require, "config.writing")
        return ok and writing.statusline() or ""
      end

      -- With margins on, the middle of the bar takes the margin colour
      local function build_theme(name)
        local theme = vim.deepcopy(require("lualine.themes." .. name))
        local margins = require("config.margins")
        if margins.enabled() then
          for _, mode in ipairs({ "normal", "inactive" }) do
            if theme[mode] and theme[mode].c then
              theme[mode].c.bg = margins.color()
            end
          end
        end
        return theme
      end

      local current_theme = "catppuccin-macchiato"

      local function setup_lualine(theme)
        current_theme = theme
        lualine.setup({
          options = {
            theme = build_theme(theme),
            -- One status bar for the whole screen, so no-neck-pain's margin
            -- windows don't get their own "[No Name]" bars
            globalstatus = true,
            component_separators = { left = "", right = "" },
            section_separators = { left = "", right = "" },
          },
          sections = {
            lualine_a = { "mode" },
            lualine_b = { "branch", "diff", "diagnostics" },
            lualine_c = { { "filename", path = 1 } },
            lualine_x = { writing_session, word_count, "filetype" },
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

      vim.api.nvim_create_autocmd("User", {
        pattern = "NoNeckPainChanged",
        callback = function() setup_lualine(current_theme) end,
      })
    end,
  },
}
