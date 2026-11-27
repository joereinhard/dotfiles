return {
  {
    "catppuccin/nvim",
    name = "catppuccin",
    priority = 1000,
    config = function()
      require("catppuccin").setup({
        flavour = "macchiato",
        custom_highlights = function(colors)
          return {
            Cursor = { bg = "#dbbfff" },
          }
        end,
      })
      vim.cmd("colorscheme catppuccin")

      vim.api.nvim_create_autocmd("FileType", {
        -- nested: let ColorScheme fire so lualine and no-neck-pain follow the switch
        nested = true,
        pattern = { "markdown", "text" },
        callback = function()
          vim.cmd("Catppuccin latte")
        end,
      })

      vim.api.nvim_create_autocmd("FileType", {
        nested = true,
        pattern = "*",
        callback = function(args)
          local ft = vim.bo[args.buf].filetype
          local bt = vim.bo[args.buf].buftype
          -- no-neck-pain's margin buffers can trigger this before their
          -- buftype is set, so skip them explicitly
          if ft == "no-neck-pain" then return end
          if ft ~= "markdown" and ft ~= "text" and bt == "" then
            vim.cmd("Catppuccin macchiato")
          end
        end,
      })
    end,
  },
} 
