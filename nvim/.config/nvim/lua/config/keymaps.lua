vim.g.mapleader = ","

vim.keymap.set("n", ";", ":")
vim.keymap.set("n", "<C-l>", ":nohlsearch<CR><C-l>")

vim.cmd("command! WQ wq")
vim.cmd("command! Wq wq")
vim.cmd("command! W w")
vim.cmd("command! Q q")

vim.keymap.set('i', ';;', '—', { noremap = true })

-- Shortcuts to invoke plugins and other custom behavior
vim.cmd("command! TT lua require('telescope').extensions.thesaurus.lookup()")
-- Seed the prompt via default_text: the plugin's *_for_word_under_cursor
-- variants insert the word before Telescope watches the prompt, so no search runs.
vim.api.nvim_create_user_command("DD", function()
  require("telescope").extensions.telescope_words.search_dictionary({ default_text = vim.fn.expand("<cword>") })
end, {})
vim.cmd("command! -nargs=1 DC DimContext <args>")
