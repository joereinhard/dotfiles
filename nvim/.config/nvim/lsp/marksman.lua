-- marksman: markdown language server (link completion, go to definition,
-- backlinks via references, rename, broken-link warnings).
-- Enabled in config/notes.lua. Cross-note features need a project root: a
-- .marksman.toml (can be empty) or a git repo at the top of the notes folder.
return {
  cmd = { "marksman", "server" },
  filetypes = { "markdown" },
  root_markers = { ".marksman.toml", ".git" },
}
