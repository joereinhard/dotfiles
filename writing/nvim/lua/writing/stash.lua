-- Stash: move selected text out of a file into the project's stash.md,
-- newest first, each entry under a comment saying where and when it came
-- from. The first time, it asks which folder to make stash.md in (the
-- project folder by default: where writing-log.md is, else .marksman.toml
-- or .git, else the file's folder). After that the stash is the nearest
-- stash.md above the file, else any in the project (`display: stash` in
-- its front matter tells it apart from other files called stash.md):
--
--   <!-- chapters/ch03.md · 2026-12-05 14:32 -->
--   She waited on the platform.
--
-- The stash's front matter (`display: stash`) keeps it out of word counts,
-- so stashing counts as words removed from the file it came from.
--
-- Undo is linked: undoing the stash in the file it came from (u, :earlier,
-- …) takes the entry out of the stash again, and redo puts it back. This
-- lasts while Neovim runs (not through a persistent undofile after a
-- restart), and an entry edited by hand in the stash is left alone.
--
-- :Stash (from visual mode) or require("writing.stash").stash() in a
-- visual mapping. The stash is edited in its buffer if it's open (saved
-- unless it had unsaved changes already), otherwise on disk.
local M = {}

local NAME = "stash.md"
local NEW_FILE = { "---", "display: stash", "---", "", "# Stash", "" }
local HEADER = "^<!%-%- .+ · %d%d%d%d%-%d%d%-%d%d %d%d:%d%d %-%->$"

-- Stashes that undo can still take back, by source buffer:
-- { [buf] = { { seq, path, header, text, present }, … } }
local records = {}

local function notify(msg, level) vim.notify(msg, level, { title = "Stash" }) end

--- The project folder for a file: where its writing log is, else its
--- .marksman.toml or .git folder, else the file's own folder.
local function project_root(path)
  return require("writing").find_root(path)
    or vim.fs.root(path, { ".marksman.toml", ".git" })
    or vim.fs.dirname(path)
end

--- Whether a file's first lines make it a stash (front matter
--- `display: stash`, or the writing plugin's is_ignored).
local function is_stash_lines(lines)
  return require("writing").config.is_ignored(lines) == true
end

local function is_stash_file(path)
  local ok, lines = pcall(vim.fn.readfile, path, "", 20)
  return ok and is_stash_lines(lines)
end

--- The stash for a file: the nearest stash.md above it (up to the
--- project folder), else one anywhere in the project, or nil.
local function find_stash(path, root)
  local dir = vim.fs.dirname(path)
  while dir == root or vim.startswith(dir, root .. "/") do
    local candidate = dir .. "/" .. NAME
    if is_stash_file(candidate) then return candidate end
    if dir == root then break end
    dir = vim.fs.dirname(dir)
  end
  for _, candidate in ipairs(vim.fs.find(NAME, { path = root, type = "file", limit = 20 })) do
    candidate = vim.fs.normalize(candidate)
    if not candidate:find("/%.") and is_stash_file(candidate) then return candidate end
  end
end

--- Call back with the stash's path, asking which folder to make it in
--- the first time (the project folder by default).
local function with_stash(path, root, callback)
  local found = find_stash(path, root)
  if found then return callback(found) end
  vim.ui.input({
    prompt = "New stash folder: ",
    default = vim.fn.fnamemodify(root, ":~") .. "/",
    completion = "dir",
  }, function(folder)
    if not folder or vim.trim(folder) == "" then return end
    local dir = vim.fn.fnamemodify(vim.fn.expand(vim.trim(folder)), ":p"):gsub("/$", "")
    if vim.fn.isdirectory(dir) == 0 and vim.fn.mkdir(dir, "p") == 0 then
      return notify("Couldn't make " .. dir, vim.log.levels.ERROR)
    end
    local stash_path = vim.fs.normalize(dir .. "/" .. NAME)
    if vim.uv.fs_stat(stash_path) and not is_stash_file(stash_path) then
      return notify(stash_path .. " exists but isn't a stash (no `display: stash`)",
        vim.log.levels.ERROR)
    end
    callback(stash_path)
  end)
end

-- The stash file ------------------------------------------------------------

--- Change the stash: `change(lines)` returns the 0-based, end-exclusive
--- range to replace and its new lines, or nil to leave it. Returns whether
--- it changed.
local function edit_stash(path, change)
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    local s, e, new = change(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
    if not s then return false end
    local had_changes = vim.bo[buf].modified
    vim.api.nvim_buf_set_lines(buf, s, e, false, new)
    if not had_changes then
      vim.api.nvim_buf_call(buf, function() vim.cmd("silent write") end)
    end
    return true
  end
  local lines = vim.uv.fs_stat(path) and vim.fn.readfile(path) or vim.deepcopy(NEW_FILE)
  local s, e, new = change(lines)
  if not s then return false end
  for _ = s + 1, e do table.remove(lines, s + 1) end
  for i, line in ipairs(new) do table.insert(lines, s + i, line) end
  return vim.fn.writefile(lines, path) == 0
end

--- Where an entry starts (1-based), or nil.
local function find_entry(lines, header, text)
  for i, line in ipairs(lines) do
    if line == header then
      local match = true
      for j, t in ipairs(text) do
        if lines[i + j] ~= t then match = false break end
      end
      if match then return i end
    end
  end
end

--- Add an entry before the newest one (at the end if there's none yet).
local function add_entry(path, header, text)
  return edit_stash(path, function(lines)
    local entry = { header }
    vim.list_extend(entry, text)
    for i, line in ipairs(lines) do
      if line:match(HEADER) then
        table.insert(entry, "")
        return i - 1, i - 1, entry
      end
    end
    if #lines > 0 and lines[#lines] ~= "" then table.insert(entry, 1, "") end
    return #lines, #lines, entry
  end)
end

--- Take an entry out, with one blank line around it. Returns whether it
--- was found.
local function remove_entry(path, header, text)
  return edit_stash(path, function(lines)
    local i = find_entry(lines, header, text)
    if not i then return nil end
    local s, e = i - 1, i + #text -- 0-based, end-exclusive
    if lines[e + 1] == "" then
      e = e + 1
    elseif s > 0 and lines[s] == "" then
      s = s - 1
    end
    return s, e, {}
  end)
end

-- Linked undo ---------------------------------------------------------------

--- Whether undo change `seq` is part of `buf`'s current state, or nil if
--- it's no longer in the undo tree.
local function applied(buf, seq)
  local tree = vim.fn.undotree(buf)
  -- Each entry's parent; `alt` branches are other children of the parent
  local parent = {}
  local function walk(entries, from)
    local prev = from
    for _, entry in ipairs(entries) do
      parent[entry.seq] = prev
      for _, branch in ipairs(entry.alt or {}) do walk(branch, prev) end
      prev = entry.seq
    end
  end
  walk(tree.entries, 0)
  if parent[seq] == nil then return nil end
  local node = tree.seq_cur
  while node and node ~= 0 do
    if node == seq then return true end
    node = parent[node]
  end
  return false
end

--- Bring the stash in line with `buf`'s undo state.
local function sync(buf)
  local list = records[buf]
  if not list then return end
  for i = #list, 1, -1 do
    local rec = list[i]
    local now = applied(buf, rec.seq)
    if now == nil then
      table.remove(list, i)
    elseif now ~= rec.present then
      local ok
      if now then
        ok = add_entry(rec.path, rec.header, rec.text)
      else
        ok = remove_entry(rec.path, rec.header, rec.text)
      end
      if ok then
        rec.present = now
        notify(now and "Stashed again" or "Taken back from the stash")
      else
        notify("Stash entry not found (edited?); the stash is left as it is",
          vim.log.levels.WARN)
        table.remove(list, i)
      end
    end
  end
  if #list == 0 then records[buf] = nil end
end

-- Stashing ------------------------------------------------------------------

local function blank(line) return line == nil or line:match("^%s*$") ~= nil end

--- The selection as a 0-based, end-exclusive text range, from visual mode
--- (charwise or linewise) or else the last one, and whether it's linewise.
--- Leaves visual mode.
local function selection()
  local mode = vim.fn.mode()
  local a, b
  if mode == "v" or mode == "V" or mode == "\22" then
    a, b = vim.fn.getpos("v"), vim.fn.getpos(".")
    vim.cmd("normal! \27")
  else
    mode = vim.fn.visualmode()
    a, b = vim.fn.getpos("'<"), vim.fn.getpos("'>")
    if mode == "" then return nil, "Select some text to stash" end
  end
  if mode == "\22" then return nil, "Blockwise selections can't be stashed" end
  if a[2] > b[2] or (a[2] == b[2] and a[3] > b[3]) then a, b = b, a end
  local sr, er = a[2] - 1, b[2] - 1
  if mode == "V" then return { sr, 0, er, nil }, true end
  local last = vim.api.nvim_buf_get_lines(0, er, er + 1, false)[1]
  local ec = math.min(b[3] - 1, #last)
  if ec < #last then
    ec = ec + #vim.fn.strcharpart(last:sub(ec + 1), 0, 1) -- whole last character
  end
  return { sr, math.min(a[3] - 1, #(vim.api.nvim_buf_get_lines(0, sr, sr + 1, false)[1])), er, ec }, false
end

--- Remove whole rows sr..er (0-based), and a blank line next to them if
--- that would leave two in a row.
local function remove_rows(buf, sr, er)
  local count = vim.api.nvim_buf_line_count(buf)
  local above = sr > 0 and vim.api.nvim_buf_get_lines(buf, sr - 1, sr, false)[1] or nil
  local below = er + 1 < count and vim.api.nvim_buf_get_lines(buf, er + 1, er + 2, false)[1] or nil
  if blank(above) and below and blank(below) then
    er = er + 1
  elseif blank(below) and above and blank(above) then
    sr = sr - 1
  end
  vim.api.nvim_buf_set_lines(buf, sr, er + 1, false, {})
end

local move -- below

function M.stash()
  local buf = vim.api.nvim_get_current_buf()
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or vim.bo[buf].buftype ~= "" then
    notify("Stash from a saved file", vim.log.levels.WARN)
    return
  end
  path = vim.fs.normalize(path)
  local range, linewise = selection()
  if not range then return notify(linewise, vim.log.levels.WARN) end
  local sr, sc, er, ec = range[1], range[2], range[3], range[4]

  -- The text, trimmed, without blank lines around it
  local text = linewise and vim.api.nvim_buf_get_lines(buf, sr, er + 1, false)
    or vim.api.nvim_buf_get_text(buf, sr, sc, er, ec, {})
  while #text > 0 and blank(text[1]) do table.remove(text, 1) end
  while #text > 0 and blank(text[#text]) do table.remove(text) end
  if #text == 0 then return notify("Nothing to stash", vim.log.levels.WARN) end
  text[1] = text[1]:gsub("^%s+", "")
  text[#text] = text[#text]:gsub("%s+$", "")

  if is_stash_lines(vim.api.nvim_buf_get_lines(buf, 0, 20, false)) then
    return notify("That's the stash already", vim.log.levels.WARN)
  end
  local root = project_root(path)
  local source = vim.startswith(path, root .. "/") and path:sub(#root + 2) or vim.fs.basename(path)
  local header = "<!-- " .. source .. " · " .. os.date("%Y-%m-%d %H:%M") .. " -->"

  local tick = vim.api.nvim_buf_get_changedtick(buf)
  with_stash(path, root, function(stash_path)
    -- The file mustn't have changed while being asked for the folder
    if not vim.api.nvim_buf_is_valid(buf) or vim.api.nvim_buf_get_changedtick(buf) ~= tick then
      return notify("The file changed; nothing stashed", vim.log.levels.WARN)
    end
    move(buf, stash_path, header, text, sr, sc, er, ec, linewise)
  end)
end

--- Move the text from `buf` into the stash (see M.stash).
move = function(buf, stash_path, header, text, sr, sc, er, ec, linewise)
  -- Into the stash first, so nothing is lost if that fails
  if not add_entry(stash_path, header, text) then
    return notify("Couldn't write " .. stash_path, vim.log.levels.ERROR)
  end

  -- Then out of the file, as an undo step of its own
  vim.bo[buf].undolevels = vim.bo[buf].undolevels -- starts a new undo step
  if linewise then
    remove_rows(buf, sr, er)
  else
    local first = vim.api.nvim_buf_get_lines(buf, sr, sr + 1, false)[1]
    local last = vim.api.nvim_buf_get_lines(buf, er, er + 1, false)[1]
    local before, after = first:sub(1, sc), last:sub(ec + 1)
    if blank(before .. after) then
      remove_rows(buf, sr, er)
    else
      -- Don't leave a double space, or a space before punctuation
      local trailing = before:match(" +$")
      if trailing and (after == "" or after:match("^[%s%.,;:!?%)%]”’]")) then
        sc = sc - #trailing
      elseif (before == "" or trailing) and after:match("^ +") then
        ec = ec + #after:match("^ +")
      end
      vim.api.nvim_buf_set_text(buf, sr, sc, er, ec, {})
    end
  end
  if vim.api.nvim_get_current_buf() == buf then
    local cursor_row = math.min(sr + 1, vim.api.nvim_buf_line_count(buf))
    vim.api.nvim_win_set_cursor(0, { cursor_row, linewise and 0 or math.max(sc, 0) })
  end

  records[buf] = records[buf] or {}
  table.insert(records[buf], {
    seq = vim.fn.undotree(buf).seq_cur,
    path = stash_path,
    header = header,
    text = text,
    present = true,
  })
  local words = 0
  for _, line in ipairs(text) do
    for _ in line:gmatch("%S+") do words = words + 1 end
  end
  notify(string.format("Stashed %d word%s", words, words == 1 and "" or "s"))
end

-- Watching open stashes --------------------------------------------------
-- A stash open in one Neovim reloads as soon as another (say in another
-- tmux pane) stashes into it or undoes a stash, without waiting for focus.
-- A stash buffer with unsaved changes isn't reloaded (no prompt in a pane
-- you're not in); the usual check on focus asks about it instead.

local watchers = {} -- { [buf] = uv fs_event handle }

local function unwatch(buf)
  local w = watchers[buf]
  if not w then return end
  watchers[buf] = nil
  w:stop()
  if not w:is_closing() then w:close() end
end

local function watch(buf)
  unwatch(buf)
  if not vim.api.nvim_buf_is_loaded(buf) or vim.bo[buf].buftype ~= "" then return end
  local path = vim.api.nvim_buf_get_name(buf)
  if path == "" or not vim.uv.fs_stat(path) then return end
  if not is_stash_lines(vim.api.nvim_buf_get_lines(buf, 0, 20, false)) then return end
  -- Watch its folder rather than the file, which a save can replace
  local name = vim.fs.basename(path)
  local handle = vim.uv.new_fs_event()
  if not handle then return end
  local pending = false
  local ok = handle:start(vim.fs.dirname(path), {}, function(err, filename)
    if err or (filename and vim.fs.basename(filename) ~= name) or pending then return end
    pending = true
    -- A moment later, once the write is done (it can come as several events)
    vim.defer_fn(function()
      pending = false
      if watchers[buf] ~= handle or not vim.api.nvim_buf_is_loaded(buf) then return end
      if not vim.bo[buf].modified then vim.cmd.checktime(buf) end
    end, 100)
  end)
  if ok then watchers[buf] = handle else handle:close() end
end

function M.setup()
  local group = vim.api.nvim_create_augroup("WritingStash", { clear = true })
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "BufFilePost" }, {
    group = group,
    callback = function(args) watch(args.buf) end,
  })
  vim.api.nvim_create_autocmd({ "BufUnload", "BufWipeout" }, {
    group = group,
    callback = function(args) unwatch(args.buf) end,
  })
  vim.api.nvim_create_autocmd("TextChanged", {
    group = group,
    callback = function(args) if records[args.buf] then sync(args.buf) end end,
  })
  vim.api.nvim_create_autocmd("BufUnload", {
    group = group,
    callback = function(args) records[args.buf] = nil end,
  })
  vim.api.nvim_create_user_command("Stash", function() M.stash() end,
    { range = true, desc = "Move the selection to the project's stash.md" })
end

return M
