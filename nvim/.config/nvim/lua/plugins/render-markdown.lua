return {
  "MeanderingProgrammer/render-markdown.nvim",
  dependencies = {
    {
      "nvim-treesitter/nvim-treesitter",
      opts = {
        ensure_installed = { "markdown", "markdown_inline" },
      },
    },
    "nvim-tree/nvim-web-devicons",
  },
  opts = {},
}
