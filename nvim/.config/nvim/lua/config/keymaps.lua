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
vim.cmd("command! DD lua require('telescope').extensions.telescope_words.search_dictionary_for_word_under_cursor()")
vim.cmd("command! -nargs=1 DC DimContext <args>")
