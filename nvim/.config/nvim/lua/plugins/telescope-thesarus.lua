return {
  'nvim-telescope/telescope.nvim',
  dependencies = { 'rafi/telescope-thesaurus.nvim' },
  opts = {
    extensions = {
      thesaurus = {
        provider = 'datamuse',
      },
    },
  },
}
