vim.opt.clipboard = "unnamedplus"
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.breakindent = true
vim.opt.history = 500
vim.opt.expandtab = true
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.autoread = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.opt.title = true
vim.opt.swapfile = false
vim.opt.spell = true
vim.opt.spelllang = "en_us"
vim.opt.wrap = true
vim.opt.linebreak = true
-- Wrap only at spaces/tabs, not after punctuation, so a closing quote or
-- bracket stays with its word (default also breaks after . , ! ? ; : - etc.)
vim.opt.breakat = " \t"
vim.opt.errorbells = false
vim.opt.incsearch = true
vim.opt.hlsearch = true
vim.opt.guicursor = "n-v-c:block-Cursor,i:ver25-Cursor"

vim.opt.fillchars:append({ eob = " " }) -- hide ~ after the end of the buffer
