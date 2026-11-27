-- Linked notes: the marksman language server (lsp/marksman.lua) plus
-- creating notes from links that don't resolve yet.
--
-- In markdown, `gd` on a link follows it. If marksman can't find the
-- target, it asks which folder the new note goes in, then opens it as a new
-- buffer titled with the link text; it becomes a file (and any missing
-- folders are made) on :w.
--
-- Other marksman features use Neovim's default LSP keys: `grr` lists the
-- notes linking here (backlinks), `grn` renames, `K` previews a link.
-- Typing `[[` offers note names; <C-y> accepts a suggestion.
vim.lsp.enable("marksman")

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(args)
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if client and client.name == "marksman" then
      vim.lsp.completion.enable(true, client.id, args.buf, { autotrigger = true })
    end
  end,
})

--- Target of the link under the cursor and its kind ("wiki" for
--- [[Note]], "md" for [text](note.md)); nil when not on a local link.
local function link_under_cursor()
  local line = vim.api.nvim_get_current_line()
  local col = vim.api.nvim_win_get_cursor(0)[2] + 1
  local function find(pattern, kind)
    local init = 1
    while true do
      local s, e, target = line:find(pattern, init)
      if not s then return nil end
      if col >= s and col <= e then return target, kind end
      init = e + 1
    end
  end

  local target, kind = find("%[%[(.-)%]%]", "wiki")
  if target then
    -- [[Note|shown text]] and [[Note#Heading]] point at Note
    target = target:gsub("|.*$", ""):gsub("#.*$", "")
  else
    target, kind = find("%b[]%(([^)]*)%)", "md")
    if not target then return nil end
    target = target:gsub("^<(.*)>$", "%1"):gsub("#.*$", ""):gsub("%%20", " ")
    -- Web links (https:, mailto: ...) aren't notes
    if target:match("^%a[%w+.-]*:") then return nil end
  end
  target = vim.trim(target)
  if target == "" then return nil end
  return target, kind
end

-- Notes folder (marksman's project root) of the last link followed, for
-- completing folder names in the new-note prompt
local notes_root

--- Folders under the notes folder starting with `arglead`, for the prompt.
function _G.NotesFolderComplete(arglead)
  local root = notes_root or vim.fn.getcwd()
  local folders = {}
  for _, dir in ipairs(vim.fn.glob(root .. "/" .. arglead .. "*/", false, true)) do
    folders[#folders + 1] = dir:sub(#root + 2)
  end
  return folders
end

--- Edit `path`; if the file doesn't exist yet, start it with a heading.
local function edit_note(path, title)
  path = vim.fs.normalize(path)
  local exists = vim.uv.fs_stat(path) ~= nil
  vim.cmd.edit(vim.fn.fnameescape(path))
  if exists then return end

  vim.api.nvim_buf_set_lines(0, 0, -1, false, { "# " .. title, "", "" })
  vim.api.nvim_win_set_cursor(0, { 3, 0 })
  vim.api.nvim_create_autocmd("BufWritePre", {
    buffer = 0,
    once = true,
    callback = function(args)
      vim.fn.mkdir(vim.fn.fnamemodify(args.file, ":p:h"), "p")
    end,
  })
  vim.notify("New note: " .. vim.fn.fnamemodify(path, ":~:.") .. " (:w to create it)")
end

--- Open the note a link points to, as a new titled buffer if it's missing.
--- Paths are relative to the current note's folder. Wiki links name the
--- note by its title, so their file names are lowercase with underscores:
--- [[Mara Voss]] is mara_voss.md, titled "# Mara Voss" (marksman matches
--- wiki links to titles). [text](path.md) links use the path as written.
---
--- A new note from a title-only wiki link asks which folder to put it in
--- (relative to the notes folder `root`; default: the current note's
--- folder; <Tab> completes, <Esc> cancels). marksman finds it by title
--- wherever it goes, so the link stays [[Harbor Town]].
local function open_note(target, kind, root)
  local file = target
  if kind == "wiki" then file = file:lower():gsub("%s+", "_") end
  if kind == "wiki" and not file:match("%.md$") or vim.fn.fnamemodify(file, ":e") == "" then
    file = file .. ".md"
  end
  local title = vim.fn.fnamemodify(target, kind == "wiki" and ":t" or ":t:r")
  if file:match("^/") or file:match("^~") then return edit_note(file, title) end

  local here = vim.fn.expand("%:p:h")
  local path = here .. "/" .. file
  if vim.uv.fs_stat(path) or kind ~= "wiki" or target:find("/") then
    return edit_note(path, title)
  end

  root = root and vim.fs.normalize(root) or here
  if here ~= root and not vim.startswith(here, root .. "/") then root = here end
  notes_root = root
  local default = here == root and "" or here:sub(#root + 2) .. "/"
  vim.ui.input({
    prompt = "New note folder: ",
    default = default,
    completion = "customlist,v:lua.NotesFolderComplete",
  }, function(folder)
    if not folder then return end
    folder = vim.trim(folder):gsub("^/+", ""):gsub("/+$", "")
    edit_note((folder == "" and root or root .. "/" .. folder) .. "/" .. file, title)
  end)
end

--- Follow the link under the cursor: marksman first, else open/create it.
local function follow_link()
  local target, kind = link_under_cursor()
  local client = vim.lsp.get_clients({ bufnr = 0, name = "marksman" })[1]
  if not client then
    if target then open_note(target, kind) end
    return
  end
  local win = vim.api.nvim_get_current_win()
  local params = vim.lsp.util.make_position_params(win, client.offset_encoding)
  client:request("textDocument/definition", params, function(_, result)
    if result and not vim.tbl_isempty(result) then
      local location = vim.islist(result) and result[1] or result
      vim.lsp.util.show_document(location, client.offset_encoding, { focus = true })
    elseif target then
      open_note(target, kind, client.root_dir)
    else
      vim.notify("No link under the cursor", vim.log.levels.INFO)
    end
  end, 0)
end

vim.api.nvim_create_autocmd("FileType", {
  pattern = "markdown",
  callback = function(args)
    vim.keymap.set("n", "gd", follow_link, {
      buffer = args.buf,
      desc = "Follow link (create the note if missing)",
    })
  end,
})
