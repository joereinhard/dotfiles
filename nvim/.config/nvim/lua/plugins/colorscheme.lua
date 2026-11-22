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
        pattern = { "markdown", "text" },
        callback = function()
          vim.cmd("Catppuccin latte")
        end,
      })

      vim.api.nvim_create_autocmd("FileType", {
        pattern = "*",
        callback = function()
          local ft = vim.bo.filetype
          local bt = vim.bo.buftype
          if ft ~= "markdown" and ft ~= "text" and bt == "" then
            vim.cmd("Catppuccin macchiato")
          end
        end,
      })
    end,
  },
} 
