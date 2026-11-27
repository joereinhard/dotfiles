-- Add/delete/replace surrounding pairs: sa (add), sd (delete), sr (replace),
-- e.g. `saiw"` quotes a word, `sd(` removes parentheses, `sr'"` swaps quotes.
-- In visual mode, `sa` + the pair wraps the selection.
-- Extra pair `L`: a wiki link, so `saiwL` turns a word into [[word]] and
-- `sdL` unlinks it (lowercase `l`/`n` are taken: `sdl` = previous pair).
return {
  "nvim-mini/mini.surround",
  version = false,
  opts = {
    custom_surroundings = {
      L = {
        input = { "%[%[().-()%]%]" },
        output = { left = "[[", right = "]]" },
      },
    },
  },
}
