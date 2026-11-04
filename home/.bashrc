# .bashrc

# ble.sh: fish-style autosuggestions + syntax highlighting (attached at the end of this file)
if [[ $- == *i* ]]; then
    for f in ~/.local/share/blesh/ble.sh /usr/share/blesh/ble.sh; do
        [[ -f $f ]] && { source "$f" --noattach; break; }
    done
    unset f
fi

# Global definitions (Arch reads /etc/bash.bashrc by itself; this covers Fedora)
if [ -f /etc/bashrc ]; then
    . /etc/bashrc
fi

# User specific environment
if ! [[ "$PATH" =~ "$HOME/.local/bin:$HOME/bin:" ]]; then
    PATH="$HOME/.local/bin:$HOME/bin:$PATH"
fi
export PATH

# User specific aliases and functions
if [ -d ~/.bashrc.d ]; then
    for rc in ~/.bashrc.d/*; do
        if [ -f "$rc" ]; then
            . "$rc"
        fi
    done
fi
unset rc

# fastfetch with a 3D-spinning trans-flag logo (~/.local/bin/fedorafetch)
alias fastfetch='fedorafetch --trans'
# run it when a terminal opens (not in Claude Code's or other non-interactive shells)
if [[ $- == *i* && -t 0 && -t 1 && -z ${CLAUDECODE-} ]] && command -v fedorafetch >/dev/null; then
    fedorafetch --trans
fi

[[ ${BLE_VERSION-} ]] && ble-attach
