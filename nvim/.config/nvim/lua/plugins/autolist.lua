return {
  "gaoDean/autolist.nvim",
  ft = {
    "markdown",
    "text",
    "tex",
    "plaintex",
    "norg",
  },
  config = function()
    require("autolist").setup()

    vim.api.nvim_create_autocmd("FileType", {
      pattern = { "markdown", "text", "tex", "plaintex", "norg" },
      callback = function()
        local opts = { buffer = true, silent = true }

        vim.keymap.set("i", "<Tab>", "<cmd>AutolistTab<cr>", opts)
        vim.keymap.set("i", "<S-Tab>", "<cmd>AutolistShiftTab<cr>", opts)
        vim.keymap.set("i", "<CR>", "<CR><cmd>AutolistNewBullet<cr>", opts)
        vim.keymap.set("n", "o", "o<cmd>AutolistNewBullet<cr>", opts)
        vim.keymap.set("n", "O", "O<cmd>AutolistNewBulletBefore<cr>", opts)
        vim.keymap.set("n", "<CR>", "<cmd>AutolistToggleCheckbox<cr><CR>", opts)
        vim.keymap.set("n", "<leader>r", "<cmd>AutolistRecalculate<cr>", opts)

        -- cycle list types
        vim.keymap.set("n", "<leader>cn", "<cmd>AutolistCycleNext<cr>", opts)
        vim.keymap.set("n", "<leader>cp", "<cmd>AutolistCyclePrev<cr>", opts)

        -- motions to recalculate list on change
        vim.keymap.set("n", ">>", ">><cmd>AutolistRecalculate<cr>", opts)
        vim.keymap.set("n", "<<", "<<<cmd>AutolistRecalculate<cr>", opts)
        vim.keymap.set("n", "dd", "dd<cmd>AutolistRecalculate<cr>", opts)
        vim.keymap.set("v", "d", "d<cmd>AutolistRecalculate<cr>", opts)
      end,
    })
  end,
}
