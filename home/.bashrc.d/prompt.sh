# Tahoe-style prompt with a custom "azel" label (pairs with the Konsole Tahoe profile)
[[ $- == *i* ]] || return

PROMPT_LABEL="azel"

for f in /usr/share/git/completion/git-prompt.sh /usr/share/git-core/contrib/completion/git-prompt.sh; do
    [ -f "$f" ] && . "$f" && break
done; unset f
GIT_PS1_SHOWDIRTYSTATE=1
GIT_PS1_SHOWUNTRACKEDFILES=1

__tahoe_prompt() {
    local status=$?
    local reset='\[\e[0m\]'
    local accent='\[\e[38;2;0;113;227m\]'          # blue
    local pill_fg='\[\e[1;38;2;255;255;255m\]'
    local pill_bg='\[\e[48;2;0;113;227m\]'
    local dir='\[\e[1;38;2;36;36;40m\]'
    local dim='\[\e[38;2;142;142;150m\]'
    local git='\[\e[38;2;165;80;214m\]'
    local arrow='\[\e[38;2;40;156;82m\]'
    (( status != 0 )) && arrow='\[\e[38;2;215;58;73m\]'

    local branch=""
    if declare -F __git_ps1 >/dev/null; then
        branch=$(__git_ps1 '%s')
        [ -n "$branch" ] && branch=" ${dim}on ${git} ${branch}"
    fi

    PS1="\n${dim}╭─${accent}${pill_bg}${pill_fg} ${PROMPT_LABEL} ${reset}${accent}${reset} ${dir}\w${reset}${branch}${reset}\n${dim}╰─${arrow}❯${reset} "
}
# Starship (~/.config/starship.toml) takes over when installed; Tahoe prompt is the fallback
if command -v starship >/dev/null; then
    eval "$(starship init bash)"
else
    PROMPT_COMMAND="__tahoe_prompt${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
fi

