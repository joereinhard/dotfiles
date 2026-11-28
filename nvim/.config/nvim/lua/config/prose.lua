-- Prose manuscripts: markdown files whose front matter contains
--
--   ---
--   display: prose
--   ---
--
-- get a writing layout: centred headings without icons, no line numbers,
-- side margins (see plugins/no-neck-pain.lua) and hidden front matter.
-- Other markdown files keep the normal look.
--
-- The check reruns on leaving insert mode, on normal-mode edits and on save,
-- so adding or removing the line takes effect without reopening the file.
-- `vim.b.prose` holds the result; a `User ProseChanged` event fires when it
-- changes. `:Frontmatter` shows/hides the front matter.
local M = {}

local MAX_FRONTMATTER_LINES = 50

-- Blank rows above the text at the top of a prose page
local TOP_PADDING = 2

-- render-markdown settings layered on top of the normal ones for prose
local prose_render = {
  heading = {
    -- An empty icon (not an empty list) so the '#'s still get hidden;
    -- "inline" replaces them with the icon instead of overlaying it
    icons = { "" },
    position = "inline",
    sign = false,
    left_margin = 0.5, -- centred
  },
  -- No rule lines (render-markdown would also draw them on the front
  -- matter's '---' lines). Scene breaks are drawn centred by render_breaks
  -- below instead.
  dash = { enabled = false },
  -- Comments (<!-- -->) are hidden by config/prose_comments.lua instead
  html = { comment = { conceal = false } },
  -- Keep hidden text hidden on the cursor line in normal mode (so comments
  -- stay hidden); insert mode shows the raw text for editing
  win_options = { concealcursor = { rendered = "n" } },
}

--- First and last line (1-based) of the YAML front matter in `lines`, if any.
function M.frontmatter_range_of(lines)
  if lines[1] ~= "---" then return nil end
  for i = 2, math.min(#lines, MAX_FRONTMATTER_LINES) do
    if lines[i] == "---" or lines[i] == "..." then return 1, i end
  end
  return nil
end

--- First and last line (1-based) of the buffer's YAML front matter, if any.
function M.frontmatter_range(buf)
  return M.frontmatter_range_of(vim.api.nvim_buf_get_lines(buf, 0, MAX_FRONTMATTER_LINES, false))
end

--- Whether markdown `lines` have front matter saying `display: prose`
--- (also for files that aren't open).
function M.detect_lines(lines)
  local first, last = M.frontmatter_range_of(lines)
  if not first then return false end
  for i = first + 1, last - 1 do
    local value = lines[i]:match("^display:%s*(.-)%s*$")
    if value then
      value = value:gsub("^['\"](.*)['\"]$", "%1")
      return value == "prose"
    end
  end
  return false
end

--- Whether the buffer's front matter says `display: prose`.
function M.detect(buf)
  if vim.bo[buf].filetype ~= "markdown" then return false end
  return M.detect_lines(vim.api.nvim_buf_get_lines(buf, 0, MAX_FRONTMATTER_LINES, false))
end

function M.is_prose(buf)
  return vim.b[buf or 0].prose == true
end

local function normal_window(win)
  local buf = vim.api.nvim_win_get_buf(win)
  return vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "no-neck-pain"
    and vim.api.nvim_win_get_config(win).relative == ""
end

-- Per-window settings for prose, back to the global settings otherwise:
-- no line numbers. Windows with margins (prose and text files) also get
-- page-coloured padding between the text and the margins (see
-- config/margins.lua).
local function apply_window_options(win)
  if not normal_window(win) then return end
  local prose = M.is_prose(vim.api.nvim_win_get_buf(win))
  for _, opt in ipairs({ "number", "relativenumber" }) do
    local value = not prose and vim.api.nvim_get_option_value(opt, { scope = "global" })
    vim.api.nvim_set_option_value(opt, value, { win = win, scope = "local" })
  end
  local ft = vim.bo[vim.api.nvim_win_get_buf(win)].filetype
  local has_margins = prose or ft == "text"
  local winhl = {}
  if has_margins then winhl[#winhl + 1] = "WinSeparator:MarginGap" end
  local value = #winhl > 0 and table.concat(winhl, ",") or vim.api.nvim_get_option_value("winhighlight", { scope = "global" })
  vim.api.nvim_set_option_value("winhighlight", value, { win = win, scope = "local" })
  local padding = require("config.margins").PADDING
  local statuscol = has_margins and string.rep(" ", padding) or vim.api.nvim_get_option_value("statuscolumn", { scope = "global" })
  vim.api.nvim_set_option_value("statuscolumn", statuscol, { win = win, scope = "local" })
end

-- Front matter is hidden completely (whole lines, no screen rows; Neovim
-- 0.11+ `conceal_lines`), together with the blank lines after it, so the page
-- starts with the text, after TOP_PADDING blank rows. `:Frontmatter` shows
-- it again. The cursor is kept out of the hidden lines, so it never sits
-- somewhere invisible.
local frontmatter_ns = vim.api.nvim_create_namespace("prose_frontmatter")

--- Last line (1-based) hidden at the top of a prose buffer, or nil.
function M.hidden_frontmatter_end(buf)
  if not M.is_prose(buf) or vim.b[buf].frontmatter_shown then return nil end
  local first, last = M.frontmatter_range(buf)
  if not first then return nil end
  local count = vim.api.nvim_buf_line_count(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, last, math.min(last + 20, count), false)
  for _, line in ipairs(lines) do
    if line:match("%S") then break end
    last = last + 1
  end
  return last
end

function M.render_frontmatter(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.api.nvim_buf_clear_namespace(buf, frontmatter_ns, 0, -1)
  local last = M.hidden_frontmatter_end(buf)
  if not last then return end
  vim.api.nvim_buf_set_extmark(buf, frontmatter_ns, 0, 0, {
    end_row = last - 1,
    conceal_lines = "",
  })
  if last < vim.api.nvim_buf_line_count(buf) then
    local padding = {}
    for i = 1, TOP_PADDING do padding[i] = { { "", "" } } end
    vim.api.nvim_buf_set_extmark(buf, frontmatter_ns, last, 0, {
      virt_lines = padding,
      virt_lines_above = true,
    })
  end
end

-- Move the cursor below hidden front matter if it lands inside it
local function keep_cursor_out(win)
  local buf = vim.api.nvim_win_get_buf(win)
  local last = M.hidden_frontmatter_end(buf)
  if not last or last >= vim.api.nvim_buf_line_count(buf) then return end
  if vim.api.nvim_win_get_cursor(win)[1] <= last then
    vim.api.nvim_win_set_cursor(win, { last + 1, 0 })
  end
end

-- Give the buffer its own render-markdown settings. render-markdown caches
-- settings per buffer (an internal detail), so replace that cache entry. It
-- also ignores re-renders within its debounce window (100ms) of its own, so
-- the forced re-render waits until that has passed.
local function apply_render(buf)
  local ok, state = pcall(require, "render-markdown.state")
  if not ok then return end
  local config = M.is_prose(buf) and prose_render or nil
  state.cache[buf] = nil
  state.get(buf, config)
  vim.defer_fn(function()
    if vim.api.nvim_buf_is_valid(buf) then
      require("render-markdown.api").render({ buf = buf })
    end
  end, 150)
end

-- Scene breaks (`* * *`, `***`, `---` between paragraphs): drawn centred and dimmed
-- over the typed text. The line under the cursor shows as typed, so it can
-- be edited. Found with treesitter, so the front matter's `---` lines (not
-- breaks) are left alone.
local breaks_ns = vim.api.nvim_create_namespace("prose_scene_breaks")
local breaks_query

function M.render_breaks(buf)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.api.nvim_buf_clear_namespace(buf, breaks_ns, 0, -1)
  if not M.is_prose(buf) then return end
  local win = vim.fn.bufwinid(buf)
  if win == -1 then return end
  local ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
  if not ok or not parser then return end
  breaks_query = breaks_query or vim.treesitter.query.parse("markdown", "(thematic_break) @break")
  local width = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
  local cursor_row = vim.api.nvim_win_get_cursor(win)[1] - 1
  local tree = parser:parse()[1]
  for _, node in breaks_query:iter_captures(tree:root(), buf) do
    local row = node:range()
    if row ~= cursor_row then
      local text = vim.trim(vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or "")
      local pad = math.max(0, math.floor((width - vim.fn.strdisplaywidth(text)) / 2))
      vim.api.nvim_buf_set_extmark(buf, breaks_ns, row, 0, {
        virt_text = { { string.rep(" ", pad) .. text, "Comment" } },
        virt_text_pos = "overlay",
      })
    end
  end
end

local function apply(buf)
  apply_render(buf)
  M.render_breaks(buf)
  M.render_frontmatter(buf)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    apply_window_options(win)
    keep_cursor_out(win)
  end
end

--- Re-check the buffer; apply and announce if prose status changed.
--- `force` re-applies even when unchanged (e.g. after the file is reloaded).
function M.update(buf, force)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= "markdown" then return end
  local prose = M.detect(buf)
  local changed = prose ~= M.is_prose(buf)
  if not changed and not force then return end
  vim.b[buf].prose = prose
  apply(buf)
  if changed then
    vim.api.nvim_exec_autocmds("User", { pattern = "ProseChanged", data = { buf = buf } })
  end
end

require("config.margins").set_highlights()

local group = vim.api.nvim_create_augroup("Prose", { clear = true })

vim.api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = "markdown",
  callback = function(args)
    vim.schedule(function() M.update(args.buf, true) end)
  end,
})

vim.api.nvim_create_autocmd({ "InsertLeave", "TextChanged", "BufWritePost" }, {
  group = group,
  callback = function(args) M.update(args.buf) end,
})

-- A window showing a different buffer needs its window options set
vim.api.nvim_create_autocmd("BufWinEnter", {
  group = group,
  callback = function()
    local win = vim.api.nvim_get_current_win()
    apply_window_options(win)
    keep_cursor_out(win)
  end,
})

vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
  group = group,
  callback = function(args)
    if M.is_prose(args.buf) then M.render_frontmatter(args.buf) end
  end,
})

vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
  group = group,
  callback = function(args)
    if M.is_prose(args.buf) then keep_cursor_out(vim.api.nvim_get_current_win()) end
  end,
})

vim.api.nvim_create_autocmd(
  { "BufWinEnter", "TextChanged", "TextChangedI", "CursorMoved", "CursorMovedI", "WinResized" },
  {
    group = group,
    callback = function(args)
      local buf = args.event == "WinResized" and vim.api.nvim_get_current_buf() or args.buf
      if M.is_prose(buf) then M.render_breaks(buf) end
    end,
  }
)

vim.api.nvim_create_user_command("Frontmatter", function()
  local buf = vim.api.nvim_get_current_buf()
  if not M.frontmatter_range(buf) then
    vim.notify("No front matter in this file", vim.log.levels.WARN)
    return
  end
  vim.b[buf].frontmatter_shown = not vim.b[buf].frontmatter_shown
  M.render_frontmatter(buf)
  if vim.b[buf].frontmatter_shown then
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
  else
    keep_cursor_out(vim.api.nvim_get_current_win())
  end
end, { desc = "Show/hide the front matter" })

return M
