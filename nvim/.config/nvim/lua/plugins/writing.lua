-- Writing sessions and goals: the plugin lives in the dotfiles' writing/
-- package (with the writing-log command), found from where this config
-- really is, so it works wherever the dotfiles are cloned.
local config_dir = vim.fn.resolve(vim.fn.stdpath("config")) -- <dotfiles>/nvim/.config/nvim
local dotfiles = vim.fs.normalize(config_dir .. "/../../..")

return {
  dir = dotfiles .. "/writing/nvim",
  name = "writing",
  lazy = false,
  keys = {
    { "<leader>s", function() require("writing.stash").stash() end, mode = "x",
      desc = "Stash selection" },
  },
  opts = {
    -- Manuscript files are the prose files (see config/prose.lua)
    is_manuscript = function(lines) return require("config.prose").detect_lines(lines) end,
  },
}
