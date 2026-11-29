return {
  'nvim-telescope/telescope.nvim',
  dependencies = { 'rafi/telescope-thesaurus.nvim' },
  opts = {
    defaults = {
      -- Always show the preview in vertical layouts (used by :DD); the
      -- telescope-words plugin ignores per-call layout_config overrides.
      layout_config = { vertical = { preview_cutoff = 0 } },
    },
    extensions = {
      thesaurus = {
        provider = 'datamuse',
      },
    },
  },
}
