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
  opts = {
    -- Render in every mode (default is normal, command and terminal only).
    -- Prose files also rely on this: hidden front matter and comments are
    -- only hidden while rendered, so e.g. visual mode would reveal them.
    render_modes = true,
    -- Keep heading styling but drop the tinted background bar, so headings
    -- sit on the page colour like the rest of the text
    heading = {
      backgrounds = {},
    },
  },
}
