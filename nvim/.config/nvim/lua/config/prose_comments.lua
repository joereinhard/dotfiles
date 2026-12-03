-- Comments in prose manuscripts (see config/prose.lua), written as HTML
-- comments, which Pandoc drops on export and Obsidian hides. Two kinds:
--
-- Line comments, on their own line directly under a paragraph, optionally
-- anchored to a word or phrase in it ("phrase": note):
--
--   She waited on the platform. The train was late.
--   <!-- "platform": too passive? -->
--   <!-- check the timetable -->
--
-- Inline comments, inside the paragraph where they apply:
--
--   She waited on the platform. <!-- too passive? --> The train was late.
--
-- In prose buffers, comments are shown in one of three modes:
-- - `:CommentsHide` (default): comments are hidden and the cursor and word
--   motions move past them
-- - `:CommentsView`: hidden as above, plus markers and margin notes:
--   - each comment gets a small dimmed numbered marker (①②…), numbered in
--     order within its paragraph, after the anchored phrase, or at the end
--     of the paragraph without an anchor (or if the phrase isn't found)
--   - the current paragraph's comments are listed in the right margin,
--     numbered to match, the one next to the cursor brighter
-- - `:CommentsEdit`: comments are shown raw and edited like any other text
--
-- When hidden:
-- - line comments take no screen rows (Neovim 0.11+ `conceal_lines`)
-- - inline comments' text still counts when lines wrap (a Neovim
--   limitation), so long ones leave gaps
-- - in insert mode, the cursor's paragraph shows its comments raw (line
--   comments reappear under it) for editing
-- - <leader>ca adds a line comment anchored to the word under the cursor,
--   or in visual mode to the selected words; <leader>ci adds an inline
--   comment at the cursor; ]c / [c jump between
--   comments
local M = {}

local prose = require("config.prose")

local text_ns = vim.api.nvim_create_namespace("prose_comments")
local margin_ns = vim.api.nvim_create_namespace("prose_comment_margin")

local MARKERS = { "①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩",
  "⑪", "⑫", "⑬", "⑭", "⑮", "⑯", "⑰", "⑱", "⑲", "⑳" }

local function marker(i)
  return MARKERS[i] or "•"
end

-- How comments are shown: "hide", "view" or "edit" (set by :CommentsHide,
-- :CommentsView and :CommentsEdit)
if vim.g.prose_comments_mode == nil then vim.g.prose_comments_mode = "hide" end

local function editing_raw() return vim.g.prose_comments_mode == "edit" end

local function set_highlights()
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  local comment = vim.api.nvim_get_hl(0, { name = "Comment", link = false })
  vim.api.nvim_set_hl(0, "ProseCommentMarker", { fg = comment.fg })
  vim.api.nvim_set_hl(0, "ProseCommentActive", { fg = normal.fg })
  vim.api.nvim_set_hl(0, "ProseCommentInactive", { fg = comment.fg })
end
set_highlights()

local COMMENT = "<!%-%-.-%-%->"
local LINE_COMMENT = "^%s*<!%-%-(.-)%-%->%s*$"

-- Where hiding an inline comment starts: also the space before it when a
-- space or the line end follows, so hiding it doesn't leave a double space
local function hidden_start(c, line)
  local after = line:sub(c.e + 1, c.e + 1)
  if c.s > 0 and line:sub(c.s, c.s) == " " and (after == "" or after == " ") then
    return c.s - 1
  end
  return c.s
end

-- Column just after `phrase` in `line` (extended to the end of the word, so
-- the marker goes after "platform." rather than "platform"), or nil
local function anchor_col(line, phrase)
  if not phrase or phrase == "" then return nil end
  local _, e = line:find(phrase, 1, true)
  if not e then return nil end
  while e < #line and not line:sub(e + 1, e + 1):match("%s") do e = e + 1 end
  return e
end

--- All comments in the buffer, as notes:
---   { kind = "inline", row, s, e, text, para, col, index }
---   { kind = "line", row, text, para, col, index }
--- `para` is the paragraph row the note belongs to (nil for a line comment
--- with no paragraph directly above), `col` where its marker goes (0-based),
--- and `index` its number within the paragraph. Rows are 0-based.
local cache = {}
function M.find(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  if cache[buf] and cache[buf].tick == tick then return cache[buf].data end

  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local _, fm_last = prose.frontmatter_range(buf)
  local notes, by_para, line_rows = {}, {}, {}
  local para -- paragraph that line comments below would attach to

  for i, line in ipairs(lines) do
    local row = i - 1
    if fm_last and i <= fm_last then
      para = nil
    elseif line:match(LINE_COMMENT) then
      local body = vim.trim(line:match(LINE_COMMENT))
      local phrase, text = body:match('^"(.-)"%s*:%s*(.*)$')
      if not phrase then text = body end
      local note = { kind = "line", row = row, text = vim.trim(text), para = para }
      if para then
        local para_line = lines[para + 1]
        note.col = anchor_col(para_line, phrase) or #para_line
      end
      notes[#notes + 1] = note
      line_rows[row] = note
    elseif line:match("^%s*$") then
      para = nil
    else
      para = row
      local init = 1
      while true do
        local s, e = line:find(COMMENT, init)
        if not s then break end
        notes[#notes + 1] = {
          kind = "inline", row = row, s = s - 1, e = e, para = row, col = s - 1,
          text = vim.trim(line:sub(s + 4, e - 3)),
        }
        init = e + 1
      end
    end
  end

  for _, note in ipairs(notes) do
    if note.para then
      by_para[note.para] = by_para[note.para] or {}
      table.insert(by_para[note.para], note)
    end
  end
  for _, list in pairs(by_para) do
    table.sort(list, function(a, b)
      if a.col ~= b.col then return a.col < b.col end
      return a.row < b.row
    end)
    for i, note in ipairs(list) do note.index = i end
  end

  local data = { notes = notes, by_para = by_para, line_rows = line_rows }
  cache[buf] = { tick = tick, data = data }
  return data
end

local function insert_mode()
  return vim.api.nvim_get_mode().mode:sub(1, 1) == "i"
end

--- The paragraph row the cursor belongs to (a line comment counts as part
--- of the paragraph above it).
local function cursor_para(buf, row)
  local note = M.find(buf).line_rows[row]
  if note then return note.para or row end
  return row
end

-- The paragraph shown raw for editing (insert mode), or nil
local function editing_para(buf)
  if not insert_mode() then return nil end
  local win = vim.fn.bufwinid(buf)
  if win == -1 then return nil end
  return cursor_para(buf, vim.api.nvim_win_get_cursor(win)[1] - 1)
end

local function is_hidden_line(buf, row)
  if editing_raw() then return false end
  local note = M.find(buf).line_rows[row]
  if not note then return false end
  local editing = editing_para(buf)
  return not (editing and (note.para or note.row) == editing)
end

-- Hide comments, with optional numbered markers
local function render_text(buf)
  vim.api.nvim_buf_clear_namespace(buf, text_ns, 0, -1)
  if not prose.is_prose(buf) or editing_raw() then return end
  local editing = editing_para(buf)
  local show_markers = vim.g.prose_comments_mode == "view"
  for _, note in ipairs(M.find(buf).notes) do
    local raw = editing and (note.para or note.row) == editing
    if not raw then
      if note.kind == "line" then
        vim.api.nvim_buf_set_extmark(buf, text_ns, note.row, 0, {
          end_row = note.row,
          conceal_lines = "",
        })
        if show_markers and note.para then
          vim.api.nvim_buf_set_extmark(buf, text_ns, note.para, note.col, {
            virt_text = { { marker(note.index), "ProseCommentMarker" } },
            virt_text_pos = "inline",
          })
        end
      else
        local line = vim.api.nvim_buf_get_lines(buf, note.row, note.row + 1, false)[1]
        local opts = { end_row = note.row, end_col = note.e, conceal = "" }
        if show_markers then
          opts.virt_text = { { marker(note.index), "ProseCommentMarker" } }
          opts.virt_text_pos = "inline"
        end
        vim.api.nvim_buf_set_extmark(buf, text_ns, note.row, hidden_start(note, line), opts)
      end
    end
  end
end

local function right_margin_win(main_win)
  local main_col = vim.api.nvim_win_get_position(main_win)[2]
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local b = vim.api.nvim_win_get_buf(win)
    if vim.bo[b].filetype == "no-neck-pain" and vim.api.nvim_win_get_position(win)[2] > main_col then
      return win
    end
  end
end

local function wrap(text, width)
  local lines, current = {}, ""
  for word in text:gmatch("%S+") do
    if current == "" then
      current = word
    elseif vim.fn.strdisplaywidth(current .. " " .. word) <= width then
      current = current .. " " .. word
    else
      lines[#lines + 1] = current
      current = word
    end
  end
  if current ~= "" then lines[#lines + 1] = current end
  return lines
end

-- List the current paragraph's comments in the right margin, starting level
-- with the paragraph
local last_margin_buf
local function render_margin(buf)
  if last_margin_buf and vim.api.nvim_buf_is_valid(last_margin_buf) then
    vim.api.nvim_buf_clear_namespace(last_margin_buf, margin_ns, 0, -1)
  end
  local win = vim.api.nvim_get_current_win()
  if vim.api.nvim_win_get_buf(win) ~= buf or not prose.is_prose(buf) then return end
  if vim.g.prose_comments_mode ~= "view" then return end
  local margin_win = right_margin_win(win)
  if not margin_win then return end
  local margin_buf = vim.api.nvim_win_get_buf(margin_win)
  last_margin_buf = margin_buf

  local cursor = vim.api.nvim_win_get_cursor(win)
  local row, col = cursor[1] - 1, cursor[2]
  local para = cursor_para(buf, row)
  local here = M.find(buf).by_para[para]
  if not here or #here == 0 then return end

  -- The comment that follows the cursor (comments come after what they're
  -- about), or the last one
  local active = here[#here].index
  if row == para then
    for _, note in ipairs(here) do
      if note.col >= col then active = note.index break end
    end
  end

  local info = vim.fn.getwininfo(margin_win)[1]
  local width = info.width - info.textoff - 2
  if width < 8 then return end
  local out = {}
  for i, note in ipairs(here) do
    if i > 1 then out[#out + 1] = { "", nil } end
    local hl = note.index == active and "ProseCommentActive" or "ProseCommentInactive"
    for j, chunk in ipairs(wrap(note.text, width - 2)) do
      out[#out + 1] = { (j == 1 and marker(note.index) .. " " or "  ") .. chunk, hl }
    end
  end

  local screen_row = vim.fn.screenpos(win, para + 1, 1).row
  if screen_row == 0 then return end
  local start = screen_row - vim.fn.win_screenpos(margin_win)[1]
  local height = vim.api.nvim_win_get_height(margin_win)
  local lines = vim.api.nvim_buf_line_count(margin_buf)
  for k, item in ipairs(out) do
    local lnum = start + k - 1
    if lnum >= height or lnum >= lines then break end
    if item[2] then
      vim.api.nvim_buf_set_extmark(margin_buf, margin_ns, lnum, 0, {
        virt_text = { { item[1], item[2] } },
        virt_text_pos = "overlay",
        hl_mode = "combine",
      })
    end
  end
end

-- Keep the cursor off hidden comment lines: continue past them in the
-- direction it was moving. After editing a comment (leaving insert mode on
-- it), go back to its paragraph.
local last_row = {}

-- Put the cursor on `row` the way gk/gj would: on its last screen line when
-- moving up (its first when moving down), at the screen column the cursor
-- was keeping. `win` must be the current window.
local function land(buf, win, row, up)
  local want = vim.fn.winsaveview().curswant
  local line = vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1] or ""
  vim.api.nvim_win_set_cursor(win, { row + 1, up and math.max(#line - 1, 0) or 0 })
  if want == vim.v.maxcol then
    vim.cmd("normal! g$")
    vim.fn.winrestview({ curswant = want }) -- keep sticking to line ends
  else
    local info = vim.fn.getwininfo(win)[1]
    local offset = want % math.max(info.width - info.textoff, 1)
    vim.cmd("normal! g0")
    local start, screen_line = vim.fn.wincol(), vim.fn.winline()
    while vim.fn.wincol() - start < offset do
      local before = vim.api.nvim_win_get_cursor(win)
      vim.cmd("normal! l")
      local now = vim.api.nvim_win_get_cursor(win)
      if vim.fn.winline() ~= screen_line then
        vim.api.nvim_win_set_cursor(win, before)
        break
      end
      if now[2] == before[2] then break end
    end
    -- On a first screen line the wanted column is the line's own column, so
    -- keep it for the next move even if this line is too short to reach it
    if not up then vim.fn.winrestview({ curswant = offset }) end
  end
end

local function keep_cursor_out(buf, win, back_to_para)
  local row = vim.api.nvim_win_get_cursor(win)[1] - 1
  local prev = last_row[win]
  local note = M.find(buf).line_rows[row]
  if back_to_para and note and note.para and is_hidden_line(buf, row) then
    vim.api.nvim_win_set_cursor(win, { note.para + 1, 0 })
    last_row[win] = note.para
    return
  end
  if is_hidden_line(buf, row) then
    local count = vim.api.nvim_buf_line_count(buf)
    local step = (prev and prev > row) and -1 or 1
    local target = row
    while target >= 0 and target < count and is_hidden_line(buf, target) do
      target = target + step
    end
    if target < 0 or target >= count then
      -- nothing visible that way: go the other way
      target = row
      while target >= 0 and target < count and is_hidden_line(buf, target) do
        target = target - step
      end
    end
    if target >= 0 and target < count then
      land(buf, win, target, target < row)
      row = target
    end
  end
  last_row[win] = row
end

function M.refresh(buf)
  buf = buf or vim.api.nvim_get_current_buf()
  if not vim.api.nvim_buf_is_valid(buf) then return end
  render_text(buf)
  render_margin(buf)
end

-- Where a note's marker is, as a cursor position (1-based row, 0-based col)
local function note_pos(note)
  if note.kind == "inline" then return note.row, note.s end
  if note.para then return note.para, math.max(note.col - 1, 0) end
  return nil
end

local function jump(forward)
  local buf = vim.api.nvim_get_current_buf()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1] - 1, cursor[2]
  local positions = {}
  for _, note in ipairs(M.find(buf).notes) do
    local r, c = note_pos(note)
    if r then positions[#positions + 1] = { r, c } end
  end
  table.sort(positions, function(a, b) return a[1] < b[1] or (a[1] == b[1] and a[2] < b[2]) end)
  local target
  if forward then
    for _, p in ipairs(positions) do
      if p[1] > row or (p[1] == row and p[2] > col) then target = p break end
    end
  else
    for i = #positions, 1, -1 do
      local p = positions[i]
      if p[1] < row or (p[1] == row and p[2] < col) then target = p break end
    end
  end
  if target then
    vim.api.nvim_win_set_cursor(0, { target[1] + 1, target[2] })
  else
    vim.notify("No more comments", vim.log.levels.INFO)
  end
end

-- Add a line comment under the cursor's paragraph (after any existing
-- ones), anchored to the word under the cursor
local function add_line_comment(phrase, row)
  local buf = vim.api.nvim_get_current_buf()
  row = row or vim.api.nvim_win_get_cursor(0)[1] - 1
  local para = cursor_para(buf, row)
  local para_line = vim.api.nvim_buf_get_lines(buf, para, para + 1, false)[1] or ""
  if para_line:match("^%s*$") then
    vim.notify("Put the cursor on a paragraph to comment on it", vim.log.levels.WARN)
    return
  end
  local word = phrase or (row == para and vim.fn.expand("<cword>") or "")
  local insert_at = para + 1
  local line_rows = M.find(buf).line_rows
  while line_rows[insert_at] do insert_at = insert_at + 1 end
  local prefix = word ~= "" and string.format('<!-- "%s": ', word) or "<!-- "
  vim.api.nvim_buf_set_lines(buf, insert_at, insert_at, false, { prefix .. " -->" })
  vim.api.nvim_win_set_cursor(0, { insert_at + 1, #prefix })
  last_row[vim.api.nvim_get_current_win()] = insert_at
  vim.cmd("startinsert")
end

-- Visual mode: anchor the comment to the selected words (within one line)
local function add_line_comment_for_selection()
  local first, last = vim.fn.getpos("v"), vim.fn.getpos(".")
  local region = vim.fn.getregion(first, last, { type = vim.fn.mode() })
  vim.cmd("normal! \27") -- leave visual mode
  if first[2] ~= last[2] then
    vim.notify("Select words within one paragraph line", vim.log.levels.WARN)
    return
  end
  local phrase = vim.trim((region[1] or ""):gsub("%s+", " "))
  add_line_comment(phrase ~= "" and phrase or nil, first[2] - 1)
end

-- Add an inline comment after the character under the cursor (like `a`)
local function add_inline_comment()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local row, col = cursor[1], cursor[2]
  local line = vim.api.nvim_get_current_line()
  local at = 0
  if #line > 0 then at = col + #vim.fn.strcharpart(line:sub(col + 1), 0, 1) end
  local before, after = line:sub(1, at), line:sub(at + 1)
  local open = (before == "" or before:sub(-1) == " ") and "<!-- " or " <!-- "
  vim.api.nvim_set_current_line(before .. open .. " -->" .. after)
  vim.api.nvim_win_set_cursor(0, { row, #before + #open })
  vim.cmd("startinsert")
end

-- Word motions that step over hidden inline comments instead of through them
local function in_hidden_inline(buf, row, col)
  if editing_raw() then return false end
  local line
  for _, note in ipairs(M.find(buf).notes) do
    if note.kind == "inline" and note.row == row then
      line = line or vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
      if col >= hidden_start(note, line) and col < note.e then return true end
    end
  end
  return false
end

local WORD_KEYS = { "w", "b", "e", "ge", "W", "B", "E", "gE" }

local function word_motion(buf, keys)
  return function()
    for _ = 1, vim.v.count1 do
      local guard = 0
      repeat
        local before = vim.api.nvim_win_get_cursor(0)
        vim.cmd("normal! " .. keys)
        local now = vim.api.nvim_win_get_cursor(0)
        guard = guard + 1
        if now[1] == before[1] and now[2] == before[2] then break end
      until not (in_hidden_inline(buf, now[1] - 1, now[2]) or is_hidden_line(buf, now[1] - 1))
        or guard > 100
    end
  end
end

local function set_keymaps(buf, enable)
  local maps = {
    { "n", "<leader>ca", function() add_line_comment() end, "Add comment (own line)" },
    { "x", "<leader>ca", add_line_comment_for_selection, "Add comment on selection" },
    { "n", "<leader>ci", add_inline_comment, "Add inline comment" },
    { "n", "]c", function() jump(true) end, "Next comment" },
    { "n", "[c", function() jump(false) end, "Previous comment" },
  }
  for _, m in ipairs(maps) do
    if enable then
      vim.keymap.set(m[1], m[2], m[3], { buffer = buf, desc = m[4] })
    else
      pcall(vim.keymap.del, m[1], m[2], { buffer = buf })
    end
  end

  -- Word motions: keep any existing buffer mapping's behaviour (markdown
  -- swaps w/W and b/B, see config/autocmds.lua) and restore it afterwards
  if enable then
    local saved = vim.b[buf].prose_saved_word_maps or {}
    vim.api.nvim_buf_call(buf, function()
      for _, key in ipairs(WORD_KEYS) do
        local existing = vim.fn.maparg(key, "n", false, true)
        local is_ours = existing.desc == "Word motion (skips comments)"
        if saved[key] == nil then
          saved[key] = (existing.buffer == 1 and not is_ours) and existing or false
        end
        local underlying = saved[key] and saved[key].rhs or key
        vim.keymap.set("n", key, word_motion(buf, underlying),
          { buffer = buf, desc = "Word motion (skips comments)" })
      end
    end)
    vim.b[buf].prose_saved_word_maps = saved
  else
    local saved = vim.b[buf].prose_saved_word_maps
    if not saved then return end
    vim.api.nvim_buf_call(buf, function()
      for _, key in ipairs(WORD_KEYS) do
        pcall(vim.keymap.del, "n", key, { buffer = buf })
        if saved[key] then vim.fn.mapset("n", false, saved[key]) end
      end
    end)
    vim.b[buf].prose_saved_word_maps = nil
  end
end

local group = vim.api.nvim_create_augroup("ProseComments", { clear = true })

vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "ProseChanged",
  callback = function(args)
    local buf = args.data.buf
    set_keymaps(buf, prose.is_prose(buf))
    -- margins open a moment later; render after them
    vim.defer_fn(function() M.refresh(buf) end, 200)
  end,
})

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "NoNeckPainChanged",
  callback = function() vim.schedule(function() M.refresh() end) end,
})

vim.api.nvim_create_autocmd({
  "BufWinEnter", "CursorMoved", "CursorMovedI", "TextChanged", "TextChangedI",
  "InsertEnter", "InsertLeave", "WinScrolled", "WinResized",
}, {
  group = group,
  callback = function(args)
    local buf = vim.api.nvim_get_current_buf()
    if prose.is_prose(buf) then
      if args.event == "CursorMoved" or args.event == "InsertLeave" then
        keep_cursor_out(buf, vim.api.nvim_get_current_win(), args.event == "InsertLeave")
      end
      M.refresh(buf)
    elseif args.event == "BufWinEnter" and last_margin_buf and vim.api.nvim_buf_is_valid(last_margin_buf) then
      vim.api.nvim_buf_clear_namespace(last_margin_buf, margin_ns, 0, -1)
    end
  end,
})

local function set_mode(mode)
  vim.g.prose_comments_mode = mode
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local b = vim.api.nvim_win_get_buf(win)
    if prose.is_prose(b) then render_text(b) end
  end
  render_margin(vim.api.nvim_get_current_buf())
  vim.notify("Comments: " .. mode)
end

for name, spec in pairs({
  CommentsHide = { "hide", "Hide comments in prose and move past them" },
  CommentsView = { "view", "Hide comments in prose, with markers and margin notes" },
  CommentsEdit = { "edit", "Show comments in prose raw, to edit like other text" },
}) do
  vim.api.nvim_create_user_command(name, function() set_mode(spec[1]) end, { desc = spec[2] })
end

return M
