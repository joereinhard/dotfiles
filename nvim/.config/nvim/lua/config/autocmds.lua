-- Actively trigger autoread by checking for file changes on common events
vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "CursorHoldI" }, {
  callback = function()
    if vim.fn.mode() ~= "c" then
      vim.cmd("checktime")
    end
  end,
})

-- Notify when a buffer is reloaded due to an external file change
vim.api.nvim_create_autocmd("FileChangedShellPost", {
  callback = function()
    vim.notify("File changed on disk. Buffer reloaded.", vim.log.levels.WARN)
  end,
})

vim.api.nvim_create_autocmd("BufReadPost", {
  callback = function()
    local line = vim.fn.line("'\"")
    if line > 0 and line <= vim.fn.line("$") then
      vim.cmd("normal! g`\"zvzz")
    end
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = { "markdown", "text" },
  callback = function()
    vim.keymap.set("n", "j", "gj", { buffer = true, silent = true })
    vim.keymap.set("n", "k", "gk", { buffer = true, silent = true })
    vim.keymap.set("n", "gj", "j", { buffer = true, silent = true })
    vim.keymap.set("n", "gk", "k", { buffer = true, silent = true })
    vim.keymap.set("n", "w", "W", { buffer = true, silent = true })
    vim.keymap.set("n", "b", "B", { buffer = true, silent = true })
    vim.keymap.set("n", "W", "w", { buffer = true, silent = true })
    vim.keymap.set("n", "B", "b", { buffer = true, silent = true })
  end,
})

vim.api.nvim_create_autocmd("FileType", {
  pattern = "text",
  callback = function()
    vim.opt_local.autoindent = false
    vim.opt_local.smartindent = false
    vim.opt_local.breakindent = false
  end,
})

-- Dim all lines outside the context radius around the cursor in text buffers.
-- context=0 means only the current line is undimmed; 1 adds one above/below, etc.
local dim_context = 0

local function update_dim(buf)
  local ns = vim.api.nvim_create_namespace("line_dim")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local cursor = vim.api.nvim_win_get_cursor(0)[1] - 1
  local count = vim.api.nvim_buf_line_count(buf)
  for i = 0, count - 1 do
    if i < cursor - dim_context or i > cursor + dim_context then
      vim.api.nvim_buf_set_extmark(buf, ns, i, 0, {
        end_line = i + 1,
        end_col = 0,
        hl_group = "Comment",
        hl_eol = true,
        priority = 10,
      })
    end
  end
end

vim.api.nvim_create_user_command("DimContext", function(opts)
  dim_context = tonumber(opts.args) or 0
  local buf = vim.api.nvim_get_current_buf()
  update_dim(buf)
end, { nargs = 1, desc = "Set dim context radius for text buffers" })

vim.api.nvim_create_autocmd("FileType", {
  pattern = "text",
  callback = function()
    local buf = vim.api.nvim_get_current_buf()
    update_dim(buf)
    vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
      buffer = buf,
      callback = function() update_dim(buf) end,
    })
  end,
})

-- Add a virtual blank line after every line in text buffers for readability.
-- Display-only: the file is not modified.
local function add_line_padding(buf)
  local ns = vim.api.nvim_create_namespace("line_padding")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local count = vim.api.nvim_buf_line_count(buf)
  for i = 0, count - 1 do
    vim.api.nvim_buf_set_extmark(buf, ns, i, 0, {
      virt_lines = { {} },
      virt_lines_above = false,
    })
  end
end

vim.api.nvim_create_autocmd({ "FileType" }, {
  pattern = "text",
  callback = function()
    local buf = vim.api.nvim_get_current_buf()
    add_line_padding(buf)
    vim.api.nvim_create_autocmd({ "BufWritePost", "TextChanged", "TextChangedI" }, {
      buffer = buf,
      callback = function() add_line_padding(buf) end,
    })
  end,
})
