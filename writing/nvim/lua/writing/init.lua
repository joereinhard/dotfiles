-- Writing sessions, logged per project in writing-log.md (format: see
-- FORMAT.md next to this plugin; `writing-log` shows and sets goals).
--
-- Setup: require("writing").setup(opts), opts as in M.config below.
--
-- :WritingStart starts a session for the current file's project. The type
-- is "manuscript" for prose files (by default, front matter with
-- `display: prose`; see config.is_manuscript) and "notes" for other markdown. The session covers every markdown file
-- of that type in the project. :WritingEnd ends it, as does closing the
-- last of its files or quitting Neovim. :WritingStatus shows how it's going.
--
-- A project is the folder holding writing-log.md: the nearest one above
-- the file. Without one, :WritingStart asks for the project folder and
-- creates the log there. The log has a `## YYYY-MM-DD` heading per day and
-- a table row per session, added when the session starts and rewritten
-- every minute until it ends (End shows … while it runs).
--
-- Words: net change across the session's files, from each file's count
-- when first opened during the session. Total: the words in all the
-- project's files of the session's type (every prose file for manuscript,
-- every other markdown file for notes), whether or not they were opened.
-- Front matter, HTML comments and markup-only tokens (#, -, ***) aren't words.
-- Files with `display: stash` (config.is_ignored) count toward neither type.
--
-- Time: only active time counts. The clock pauses (the session goes on)
-- when, in tmux, another window is shown, the tmux session isn't attached
-- or the terminal app doesn't have focus (needs `focus-events on`); and
-- after M.config.idle seconds without a keypress while Neovim is the
-- active pane (typing in another pane of the same window keeps it running).
-- Idle time isn't counted. Checked every M.config.tick seconds, and at once
-- on focus changes and the first keypress after a pause.
local M = {}

--- Last line (1-based) of YAML front matter at the top of `lines`, or nil.
local function frontmatter_end(lines)
  if lines[1] ~= "---" then return nil end
  for i = 2, math.min(#lines, 50) do
    if lines[i] == "---" or lines[i] == "..." then return i end
  end
  return nil
end

--- The front matter's `display` value, or nil.
local function display_value(lines)
  local last = frontmatter_end(lines)
  for i = 2, (last or 1) - 1 do
    local value = lines[i]:match("^display:%s*(.-)%s*$")
    if value then return (value:gsub("^['\"](.*)['\"]$", "%1")) end
  end
end

--- Default manuscript check: front matter with `display: prose`.
local function display_prose(lines)
  return display_value(lines) == "prose"
end

--- Default check for files that aren't counted: front matter with
--- `display: stash` (see writing.stash).
local function display_stash(lines)
  return display_value(lines) == "stash"
end

M.config = {
  tick = 15, -- seconds between checks
  idle = 5 * 60, -- seconds without a keypress before pausing
  -- Whether a markdown file (its first lines) is part of the manuscript
  is_manuscript = display_prose,
  -- Whether a markdown file (its first lines) counts toward neither type
  is_ignored = display_stash,
}

--- "manuscript" or "notes" for a markdown file's first lines, or nil for a
--- file that isn't counted.
local function file_type(lines)
  if M.config.is_ignored(lines) == true then return nil end
  return M.config.is_manuscript(lines) == true and "manuscript" or "notes"
end

local LOG_NAME = "writing-log.md"
local UPDATE_INTERVAL = 60 * 1000 -- ms between log rewrites

local HEADER = {
  "| Start | End   | Type       | Words | Time | Total |",
  "|-------|-------|------------|------:|-----:|------:|",
}
-- Day tables from before the Total column; upgraded when a row is added
local OLD_HEADER = {
  "| Start | End   | Type       | Words | Time |",
  "|-------|-------|------------|------:|-----:|",
}

-- The running session, or nil:
-- { root, log, type, date, start, start_hm, files = { [path] = { base, last } },
--   timer, clock, active_secs, last_tick, active, reason }
local session

-- Time of the last keypress in Neovim
local last_activity = os.time()
-- Whether the terminal has focus, from FocusGained/FocusLost (used outside tmux)
local has_focus = true

-- Word counts by buffer, kept until the buffer changes: { [buf] = { tick, count } }
local count_cache = {}

--- Words in markdown lines, ignoring front matter, comments and markup.
local function count_lines(lines)
  local last = frontmatter_end(lines)
  local text = table.concat(lines, "\n", last and last + 1 or 1)
  text = text:gsub("<!%-%-.-%-%->", " ")
  local count = 0
  for token in text:gmatch("%S+") do
    -- a letter or digit (or any non-ASCII byte, for accented letters)
    if token:find("[%w\128-\255]") then count = count + 1 end
  end
  return count
end

--- Words in a buffer, ignoring front matter, comments and markup.
function M.count_words(buf)
  local tick = vim.api.nvim_buf_get_changedtick(buf)
  local cached = count_cache[buf]
  if cached and cached.tick == tick then return cached.count end
  local count = count_lines(vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  count_cache[buf] = { tick = tick, count = count }
  return count
end

-- Files that aren't open, kept until they change: { [path] = { mtime, type, count } }
local file_cache = {}

--- Words in all the project's markdown files of a type. Open files count
--- as they are in the editor (unsaved changes too), others as saved.
local function project_total(root, type, log)
  local open = {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    local name = vim.api.nvim_buf_get_name(buf)
    if name ~= "" and vim.api.nvim_buf_is_loaded(buf) then open[vim.fs.normalize(name)] = buf end
  end
  local total = 0
  local function add_open(buf)
    if file_type(vim.api.nvim_buf_get_lines(buf, 0, 50, false)) == type then
      total = total + M.count_words(buf)
    end
  end
  local skip = function(dir) return not dir:match("^%.") and not dir:match("/%.") and dir ~= "node_modules" end
  for name, kind in vim.fs.dir(root, { depth = 20, skip = skip }) do
    local path = root .. "/" .. name
    if kind == "file" and name:match("%.md$") and path ~= log then
      local buf = open[path]
      if buf then
        add_open(buf)
        open[path] = nil
      else
        local stat = vim.uv.fs_stat(path)
        local mtime = stat and stat.mtime.sec .. "." .. stat.mtime.nsec
        local cached = file_cache[path]
        if not cached or cached.mtime ~= mtime then
          local ok, lines = pcall(vim.fn.readfile, path)
          lines = ok and lines or {}
          cached = {
            mtime = mtime,
            type = file_type(lines),
            count = count_lines(lines),
          }
          file_cache[path] = cached
        end
        if cached.type == type then total = total + cached.count end
      end
    end
  end
  -- New files that are open but not saved yet
  for path, buf in pairs(open) do
    if vim.startswith(path, root .. "/") and path:match("%.md$") and path ~= log
      and vim.bo[buf].buftype == "" and not vim.uv.fs_stat(path) then
      add_open(buf)
    end
  end
  return total
end

local function buf_path(buf)
  local name = vim.api.nvim_buf_get_name(buf)
  return name ~= "" and vim.fs.normalize(name) or nil
end

local function buf_type(buf)
  return file_type(vim.api.nvim_buf_get_lines(buf, 0, 50, false))
end

--- Whether the buffer is one of the running session's files.
local function in_session(buf)
  if not session or not vim.api.nvim_buf_is_valid(buf) then return false end
  if vim.bo[buf].filetype ~= "markdown" or vim.bo[buf].buftype ~= "" then return false end
  local path = buf_path(buf)
  return path ~= nil and path ~= session.log
    and vim.startswith(path, session.root .. "/")
    and buf_type(buf) == session.type
end

--- Start counting a session file, if it isn't counted yet.
local function track(buf)
  if not in_session(buf) then return end
  local path = buf_path(buf)
  if session.files[path] then return end
  local words = M.count_words(buf)
  session.files[path] = { base = words, last = words }
end

local function words_written()
  local total = 0
  for path, file in pairs(session.files) do
    local buf = vim.fn.bufnr(path)
    if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
      file.last = M.count_words(buf)
    end
    total = total + file.last - file.base
  end
  return total
end

-- The clock -----------------------------------------------------------------

--- Seconds of writing time so far.
local function active_seconds()
  local running = session.active and math.max(0, os.time() - session.last_tick) or 0
  return session.active_secs + running
end

--- Why the clock should be paused ("window", "detached", "unfocused" or
--- "idle"), or nil if it should run. Calls back with the answer.
local function pause_reason(callback)
  local function idle() return os.time() - last_activity >= M.config.idle end
  local pane = vim.env.TMUX_PANE
  if not vim.env.TMUX or not pane then
    if not has_focus then return callback("unfocused") end
    return callback(idle() and "idle" or nil)
  end
  -- This pane's window and pane state, then the session's clients
  local cmd = {
    "tmux", "display-message", "-p", "-t", pane, "#{window_active} #{pane_active}",
    ";", "list-clients", "-t", pane, "-F", "#{client_flags}",
  }
  vim.system(cmd, { text = true }, vim.schedule_wrap(function(result)
    if result.code ~= 0 then return callback(nil) end
    local lines = vim.split(vim.trim(result.stdout), "\n")
    local window_active, pane_active = (lines[1] or ""):match("^(%d) (%d)$")
    local attached, focused = false, false
    for i = 2, #lines do
      if lines[i]:find("attached") then attached = true end
      if lines[i]:find("focused") then focused = true end
    end
    if not attached then return callback("detached") end
    if window_active ~= "1" then return callback("window") end
    if not focused then return callback("unfocused") end
    if pane_active == "1" and idle() then return callback("idle") end
    callback(nil)
  end))
end

--- Add the time since the last check if the clock was running. Going
--- idle counts only up to the last keypress, taking back what earlier
--- checks added since then (the clock ran all that time: resuming counts
--- as activity, below).
local function settle(reason)
  local now = os.time()
  if session.active then
    local until_time = reason == "idle" and math.min(now, last_activity) or now
    session.active_secs = math.max(0, session.active_secs + until_time - session.last_tick)
  elseif reason == nil then
    last_activity = math.max(last_activity, now)
  end
  session.last_tick = now
  session.active = reason == nil
  session.reason = reason
end

--- Check whether the clock should run, and update it.
local function tick()
  if not session or session.checking then return end
  session.checking = true
  local this = session
  pause_reason(function(reason)
    this.checking = false
    if session ~= this then return end
    settle(reason)
  end)
end

local function format_time(seconds)
  local minutes = math.floor(seconds / 60)
  return string.format("%d:%02d", math.floor(minutes / 60), minutes % 60)
end

local function format_words(words)
  return (words >= 0 and "+" or "") .. words
end

--- Pad to a display width (string.format counts bytes, and … is 3 bytes)
local function pad(text, width, right)
  local fill = string.rep(" ", math.max(0, width - vim.fn.strdisplaywidth(text)))
  return right and fill .. text or text .. fill
end

--- Start of a session's row, enough to find it again: "| 09:14 | …     | notes      |"
local function row_prefix(start_hm, end_hm, type)
  return "| " .. pad(start_hm, 5) .. " | " .. pad(end_hm, 5) .. " | " .. pad(type, 10) .. " |"
end

--- 12345 -> "12,345"
local function format_count(count)
  local text = tostring(count)
  repeat
    local n
    text, n = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
  until n == 0
  return text
end

local function format_row(start_hm, end_hm, type, words, seconds, total)
  return row_prefix(start_hm, end_hm, type)
    .. " " .. pad(format_words(words), 5, true) .. " | " .. pad(format_time(seconds), 4, true)
    .. " | " .. pad(format_count(total), 5, true) .. " |"
end

-- The log file -------------------------------------------------------------

local function read_log(path)
  local ok, lines = pcall(vim.fn.readfile, path)
  return ok and lines or {}
end

local function write_log(path, lines)
  vim.fn.writefile(lines, path)
  -- Reload it if it's open in a buffer
  local buf = vim.fn.bufnr(path)
  if buf ~= -1 and vim.api.nvim_buf_is_loaded(buf) then
    vim.cmd.checktime(buf)
  end
end

--- Line index of the `## date` heading, or nil.
local function find_day(lines, date)
  for i, line in ipairs(lines) do
    if line == "## " .. date then return i end
  end
end

--- Line index of this session's row, or nil.
local function find_row(lines)
  local day = find_day(lines, session.date)
  if not day then return nil end
  local prefix = row_prefix(session.start_hm, "…", session.type)
  for i = day + 1, #lines do
    if lines[i]:match("^## ") then break end
    if vim.startswith(lines[i], prefix) then return i end
  end
end

--- Add a row for the session under today's heading (made if missing).
local function add_row(row)
  local lines = read_log(session.log)
  local day = find_day(lines, session.date)
  if not day then
    while #lines > 0 and lines[#lines] == "" do table.remove(lines) end
    vim.list_extend(lines, { "", "## " .. session.date, "", HEADER[1], HEADER[2], row })
  else
    -- After the last table line of that day
    local at = day
    for i = day + 1, #lines do
      if lines[i]:match("^## ") then break end
      if lines[i]:match("^|") then at = i end
      -- An older table gets the Total column's header
      if lines[i] == OLD_HEADER[1] then lines[i] = HEADER[1] end
      if lines[i] == OLD_HEADER[2] then lines[i] = HEADER[2] end
    end
    if at == day then
      table.insert(lines, day + 1, "")
      table.insert(lines, day + 2, HEADER[1])
      table.insert(lines, day + 3, HEADER[2])
      at = day + 3
    end
    table.insert(lines, at + 1, row)
  end
  write_log(session.log, lines)
end

--- Rewrite the session's row with the current totals.
local function update_row(end_hm)
  local lines = read_log(session.log)
  local row = format_row(session.start_hm, end_hm or "…", session.type, words_written(), active_seconds(),
    project_total(session.root, session.type, session.log))
  local i = find_row(lines)
  if i then
    lines[i] = row
    write_log(session.log, lines)
  else
    -- The row was removed by hand; add it back
    add_row(row)
  end
end

-- Sessions -----------------------------------------------------------------

--- Folder above `path` holding a writing log, or nil.
function M.find_root(path)
  local log = vim.fs.find(LOG_NAME, { upward = true, path = vim.fs.dirname(path) })[1]
  return log and vim.fs.dirname(log)
end

local function begin(buf, root)
  root = vim.fs.normalize(root)
  local log = root .. "/" .. LOG_NAME
  if not vim.uv.fs_stat(log) then
    vim.fn.mkdir(root, "p")
    vim.fn.writefile({ "# Writing log" }, log)
  end
  local now = os.time()
  session = {
    root = root,
    log = log,
    type = buf_type(buf),
    date = os.date("%Y-%m-%d", now),
    start = now,
    start_hm = os.date("%H:%M", now),
    files = {},
    active_secs = 0,
    last_tick = now,
    active = true,
  }
  last_activity = now
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then track(b) end
  end
  add_row(format_row(session.start_hm, "…", session.type, 0, 0,
    project_total(root, session.type, log)))

  session.clock = vim.uv.new_timer()
  session.clock:start(0, M.config.tick * 1000, vim.schedule_wrap(tick))
  session.timer = vim.uv.new_timer()
  session.timer:start(UPDATE_INTERVAL, UPDATE_INTERVAL, vim.schedule_wrap(function()
    if session then update_row() end
  end))
  vim.notify(string.format("Writing session started: %s (%s)",
    session.type, vim.fs.basename(root)))
end

function M.start()
  if session then
    vim.notify("A " .. session.type .. " session is already running (:WritingEnd ends it)",
      vim.log.levels.WARN)
    return
  end
  local buf = vim.api.nvim_get_current_buf()
  local path = buf_path(buf)
  if vim.bo[buf].filetype ~= "markdown" or not path then
    vim.notify("Start a writing session from a saved markdown file", vim.log.levels.WARN)
    return
  end
  if not buf_type(buf) then
    vim.notify("This file isn't counted (e.g. the stash); start from another one",
      vim.log.levels.WARN)
    return
  end
  local root = M.find_root(path)
  if root then return begin(buf, root) end

  -- First session in this project: ask where the project starts
  local default = vim.fs.root(buf, { ".marksman.toml", ".git" }) or vim.fs.dirname(path)
  vim.ui.input({
    prompt = "New writing project folder: ",
    default = vim.fn.fnamemodify(default, ":~") .. "/",
    completion = "dir",
  }, function(folder)
    if not folder or vim.trim(folder) == "" then return end
    root = vim.fn.fnamemodify(vim.fn.expand(vim.trim(folder)), ":p"):gsub("/$", "")
    if not vim.startswith(path, root .. "/") then
      vim.notify("The file isn't inside " .. folder, vim.log.levels.WARN)
      return
    end
    begin(buf, root)
  end)
end

function M.stop()
  if not session then
    vim.notify("No writing session running", vim.log.levels.WARN)
    return
  end
  for _, timer in ipairs({ session.timer, session.clock }) do
    timer:stop()
    timer:close()
  end
  -- Count the time since the last check, by the last known state
  settle(session.active and (os.time() - last_activity >= M.config.idle and "idle" or nil)
    or session.reason)
  local words, seconds = words_written(), active_seconds()
  update_row(os.date("%H:%M"))
  vim.notify(string.format("Writing session ended: %s words, %s", format_words(words), format_time(seconds)))
  session = nil
end

function M.status()
  if not session then return nil end
  return {
    type = session.type,
    root = session.root,
    words = words_written(),
    seconds = active_seconds(),
    paused = session.reason,
  }
end

--- Short status text, e.g. "✎ 0:23 +412", "⏸ 0:23 +412" while paused
--- ("" without a session).
function M.statusline()
  if not session then return "" end
  local icon = session.active and "✎" or "⏸"
  return icon .. " " .. format_time(active_seconds()) .. " " .. format_words(words_written())
end

-- Setup: autocmds and commands ---------------------------------------------

function M.setup(opts)
  M.config = vim.tbl_extend("force", M.config, opts or {})

  local group = vim.api.nvim_create_augroup("Writing", { clear = true })

  -- Count files as they're opened. A `User ProseChanged` event (data.buf)
  -- also does, for a file that just became part of the manuscript.
  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter" }, {
    group = group,
    callback = function(args) if session then track(args.buf) end end,
  })
  vim.api.nvim_create_autocmd("User", {
    group = group,
    pattern = "ProseChanged",
    callback = function(args) if session then track(args.data.buf) end end,
  })

  -- Closing the last session file ends the session. Its count is kept first.
  vim.api.nvim_create_autocmd("BufUnload", {
    group = group,
    callback = function(args)
      if not session then return end
      local path = buf_path(args.buf)
      local file = path and session.files[path]
      if not file then return end
      file.last = M.count_words(args.buf)
      count_cache[args.buf] = nil
      vim.schedule(function()
        if not session then return end
        for p in pairs(session.files) do
          local b = vim.fn.bufnr(p)
          if b ~= -1 and vim.api.nvim_buf_is_loaded(b) then return end
        end
        M.stop()
      end)
    end,
  })

  -- Keypresses keep the clock going; the first one after a pause restarts it
  vim.on_key(function()
    last_activity = os.time()
    if session and not session.active then vim.schedule(tick) end
  end, vim.api.nvim_create_namespace("writing_activity"))

  -- Focus changes: check at once (in tmux these also fire on switching panes,
  -- which tmux's state then sorts out). Coming back counts as activity.
  vim.api.nvim_create_autocmd({ "FocusGained", "FocusLost" }, {
    group = group,
    callback = function(args)
      has_focus = args.event == "FocusGained"
      if has_focus then last_activity = os.time() end
      tick()
    end,
  })

  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function() if session then M.stop() end end,
  })

  require("writing.stash").setup()

  vim.api.nvim_create_user_command("WritingStart", M.start, { desc = "Start a writing session" })
  vim.api.nvim_create_user_command("WritingEnd", M.stop, { desc = "End the writing session" })
  vim.api.nvim_create_user_command("WritingStatus", function()
    local s = M.status()
    if not s then
      vim.notify("No writing session running")
      return
    end
    vim.notify(string.format("%s session (%s): %s words, %s%s",
      s.type, vim.fs.basename(s.root), format_words(s.words), format_time(s.seconds),
      s.paused and " (paused: " .. s.paused .. ")" or ""))
  end, { desc = "Show the writing session" })
end

return M
