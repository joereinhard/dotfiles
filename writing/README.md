# writing

Writing sessions, goals and an activity grid for markdown writing projects:
a Neovim plugin that logs sessions to each project's `writing-log.md`, and a
`writing-log` command that reads it. The log format, shared by both, is in
[FORMAT.md](FORMAT.md).

## Neovim (`nvim/`)

Loaded by lazy.nvim from this folder (`nvim/.config/nvim/lua/plugins/writing.lua`):

```lua
{ dir = "<dotfiles>/writing/nvim", name = "writing", lazy = false, opts = {} }
```

- `:WritingStart` starts a session in the current file's project: the
  nearest `writing-log.md` above it, or a folder you pick the first time.
  Manuscript sessions (prose files) and notes sessions (other markdown)
  each cover all files of their type in the project.
- `:WritingEnd` ends it, as do closing its last file and quitting Neovim.
- `:WritingStatus` shows it; `require("writing").statusline()` gives
  `✎ 0:23 +412` (`⏸` while paused) for a status bar.
- Stash: `<leader>s` on a visual selection (or `:Stash`) moves the text to
  `stash.md`, newest first, under a comment saying where and when it came
  from. The first time, it asks which folder to keep the stash in (the
  project folder by default); after that it uses the nearest `stash.md`
  above the file, else any in the project. Undoing it in the file it came from takes it out of
  the stash again; redo puts it back. The stash (front matter
  `display: stash`) counts toward neither type, so stashing counts as words
  removed. A stash open in another Neovim (say another tmux pane) reloads
  as soon as it changes, unless it has unsaved changes.
- Time pauses in another tmux window, when tmux is detached or the
  terminal loses focus (needs tmux `focus-events on`), and after 5 idle
  minutes.

Options (`opts`): `tick` (seconds between pause checks, 15), `idle` (seconds
without a keypress before pausing, 300), `is_manuscript(lines)` (whether a
file's first lines make it part of the manuscript; default: front matter
`display: prose`), `is_ignored(lines)` (whether a file counts toward neither
type; default: front matter `display: stash`).

## Command line (`writing_log.py`)

Run as `writing-log`: Stow links `.local/bin/writing-log`, a symlink to
`writing_log.py`, into `~/.local/bin`.

```sh
writing-log                         # grid, length, time/words written, streak
writing-log --projects              # one grid per project below here
writing-log --manuscript            # or --notes: only that type
writing-log -v                      # + longest streak, sessions, goal history
writing-log --year 2026             # a calendar year
writing-log goal                    # goals and today's progress
writing-log goal manuscript 500w 30m [--all]
writing-log goal notes off
```

Python 3.10+, no dependencies.

## Tests

```sh
python3 -B -m unittest discover -s writing/tests
```
