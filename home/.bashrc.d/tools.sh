# Terminal tool setup (fzf, zoxide, eza, bat, btop) in Trans Night colors
[[ $- == *i* ]] || return

# fzf: Ctrl+R history, Ctrl+T files, Alt+C dirs
if command -v fzf >/dev/null; then
    eval "$(fzf --bash)"
    export FZF_DEFAULT_COMMAND='rg --files --hidden --glob "!.git"'
    export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
    export FZF_DEFAULT_OPTS="--height 45% --layout reverse --border rounded --info inline-right \
--prompt '  ' --pointer '▶' --marker '✚' \
--color bg+:#2A2344,fg:#ECE8F8,fg+:#FFFFFF,hl:#5BCEFA,hl+:#5BCEFA \
--color border:#625882,prompt:#F5A9B8,pointer:#F5A9B8,marker:#6EE7B7,info:#625882,spinner:#5BCEFA,header:#5BCEFA"
    command -v bat >/dev/null && export FZF_CTRL_T_OPTS="--preview 'bat --color=always --style=numbers --line-range :200 {}'"
fi

# zoxide: `cd` learns your folders, so `cd proj` jumps to ~/code/whatever/project
command -v zoxide >/dev/null && eval "$(zoxide init bash --cmd cd)"

# eza: ls with icons and git status
if command -v eza >/dev/null; then
    alias ls='eza --icons=auto --group-directories-first'
    alias ll='eza -l --icons=auto --group-directories-first --git --header'
    alias la='eza -la --icons=auto --group-directories-first --git --header'
    alias lt='eza --tree --level=2 --icons=auto'
fi

# bat: cat with syntax highlighting
if command -v bat >/dev/null; then
    export BAT_THEME="Dracula"
    alias cat='bat --paging=never --style=plain'
    export MANPAGER="sh -c 'col -bx | bat -l man -p'"
fi

command -v btop >/dev/null && alias top='btop'

# atuin: searchable shell history on Ctrl+R (after fzf so it wins the key)
command -v atuin >/dev/null && eval "$(atuin init bash --disable-up-arrow)"

# yazi: `y` opens the file manager and cd's to wherever you quit it
if command -v yazi >/dev/null; then
    y() {
        local tmp cwd
        tmp=$(mktemp -t yazi-cwd.XXXXXX)
        yazi "$@" --cwd-file="$tmp"
        cwd=$(<"$tmp")
        [[ -n $cwd && $cwd != "$PWD" ]] && builtin cd -- "$cwd"
        rm -f -- "$tmp"
    }
fi
