# dotfiles

Config files managed with [GNU Stow](https://www.gnu.org/software/stow/). Each
folder is a package laid out like `$HOME`; `.stowrc` targets `~`.

## Setup

```sh
git clone <repo-url> ~/Arc/code/dotfiles
cd ~/Arc/code/dotfiles && stow */
```

Then:

- Create `~/.gitconfig.local` with your `[user] email` (kept out of the repo).
- Install tmux plugins: `git clone https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm`,
  then press `` ` `` + `I` inside tmux.
- Install [marksman](https://github.com/artempyanykh/marksman) (Neovim's
  markdown language server, for linked notes): `pacman -S marksman` on Arch;
  on macOS, put the `marksman-macos` release binary in `~/.local/bin` as
  `marksman` (the Homebrew formula builds .NET from source).

To add a tool, put its config in `<tool>/` at the same path relative to `$HOME`
and run `stow <tool>`.
