-- Curly apostrophes (’) in spell checking.
--
-- Vim's English word list only knows straight apostrophes, so in
-- "wouldn’t" it treats ’ as punctuation and flags "wouldn". This builds a
-- small extra word list, "curly", holding every English word with an inner
-- apostrophe written with ’ instead ("wouldn’t", "Glokta’s"), and declares ’
-- a MIDWORD character, so a ’ between letters is part of the word.
--
-- The list is generated from the installed dictionary (plus your added
-- words) the first time it's missing, into stdpath("data")/site/spell. Delete
-- curly.utf-8.spl there to rebuild it.

local M = {}

M.dir = vim.fn.stdpath("data") .. "/site/spell"
M.spl = M.dir .. "/curly.utf-8.spl"

function M.build()
  -- Dump the current word lists (en_us and the spellfile words) into a
  -- scratch window, then throw the window away
  local saved = vim.o.spelllang
  vim.o.spelllang = "en_us"
  vim.cmd("silent spelldump")
  local dump = vim.api.nvim_buf_get_lines(0, 0, -1, false)
  vim.cmd("bwipeout!")
  vim.o.spelllang = saved

  local seen, words = {}, {}
  for _, line in ipairs(dump) do
    local word = line:gsub("/.*", "") -- drop region flags ("A's/13")
    if not word:match("^#") and word:match("[%w]'[%w]") then
      word = word:gsub("'", "’")
      if not seen[word] then
        seen[word] = true
        words[#words + 1] = word
      end
    end
  end

  local tmp = vim.fn.tempname()
  vim.fn.writefile({ "SET UTF-8", "MIDWORD '’" }, tmp .. ".aff")
  table.insert(words, 1, tostring(#words)) -- a .dic starts with its word count
  vim.fn.writefile(words, tmp .. ".dic")
  vim.fn.mkdir(M.dir, "p")
  vim.cmd("silent mkspell! " .. vim.fn.fnameescape(M.dir .. "/curly") .. " " .. vim.fn.fnameescape(tmp))
  vim.fn.delete(tmp .. ".aff")
  vim.fn.delete(tmp .. ".dic")
end

if vim.fn.filereadable(M.spl) == 0 then
  local ok, err = pcall(M.build)
  if not ok then
    vim.notify("spell_curly: couldn't build the curly word list: " .. err, vim.log.levels.WARN)
    return M
  end
end
vim.opt.spelllang:append("curly")

return M
