# Reset shell
alias boot="exec zsh -l"

# Basic auto/tab complete
autoload -U compinit
zstyle ':completion:*' menu select
zmodload zsh/complist
compinit
_comp_options+=(globdots) # Include hidden files

# Vim mode
bindkey -v

# Show directories in different color with ls
if [[ $OSTYPE == darwin* ]]; then
    alias ls='ls -G'
else
    alias ls='ls --color=auto'
fi

# Map cd to cd + ls
chpwd() ls

# Default preview with fzf
alias fzf="fzf --preview 'bat --style=numbers --color=always {} | head -500'"

# Edit line in $EDITOR with ctrl-e
autoload edit-command-line; zle -N edit-command-line
bindkey '^e' edit-command-line

# Neovim as default editor (git uses this too)
export EDITOR=nvim

# Go back shortcut
alias ..="cd .."
alias ...="cd ../.."
alias ....="cd ../../.."

# fzf configuration
[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# Zsh Autosuggestions Settings (like Fish shell)
bindkey '^ ' autosuggest-accept
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=4'

# Theme
autoload -U promptinit; promptinit
prompt pure

# Plugins: autosuggestions + syntax highlighting
if [[ $OSTYPE == darwin* ]]; then
    source ${HOMEBREW_PREFIX:-/opt/homebrew}/share/zsh-autosuggestions/zsh-autosuggestions.zsh
    source ${HOMEBREW_PREFIX:-/opt/homebrew}/opt/zsh-fast-syntax-highlighting/share/zsh-fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh
else
    # Arch package paths (untested until the move)
    [[ -r /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh ]] &&
        source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
    [[ -r /usr/share/zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh ]] &&
        source /usr/share/zsh/plugins/fast-syntax-highlighting/fast-syntax-highlighting.plugin.zsh
fi

export PATH="$HOME/.local/bin:$PATH"
