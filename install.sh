#!/usr/bin/env bash
# Installs these dotfiles on Arch Linux (KDE Plasma 6, Wayland).
#   ./install.sh            packages + KWin effects + dynamic island + files
#   ./install.sh --no-pkgs  files only (and the dynamic island build)
# Existing files are backed up to ~/.dotfiles-backup-<date>/ before being replaced.
# Run it from inside a Plasma session, then log out and back in.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
BACKUP=~/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)
SRC_HOME=/home/azel  # paths inside the configs were written for this home

PKGS=(
    # shell and terminal
    bash-completion git python openssl file python-dbus python-gobject
    fastfetch starship fzf zoxide eza bat btop ripgrep
    atuin tealdeer fd dust duf lazygit yazi
    cava cmatrix wl-clipboard
    ttf-jetbrains-mono-nerd inter-font noto-fonts-emoji
    # desktop: widgets, island, themes, Quick Look
    qt6-base qt6-declarative qt6-multimedia qt6-tools kvantum
    bluez-utils networkmanager wireplumber lm_sensors
    kinfocenter dolphin systemsettings krunner kscreen kdeconnect plasma-browser-integration
    flatpak
    # building the island and the KWin effects
    base-devel cmake extra-cmake-modules kwin
)
# official repos or AUR depending on the day: checked at install time
MAYBE_AUR=(
    cbonsai pipes.sh blesh-git
    kwin-effects-glass-git kwin-effect-rounded-corners-git
    plasma6-applets-panel-colorizer waywallen zen-browser-bin
)
# the Konsole/Yakuake configs here are the flatpak ones
FLATPAKS=(org.kde.konsole org.kde.yakuake)

build_cmake() {  # build_cmake <git url>: build and install into /usr
    local tmp; tmp=$(mktemp -d)
    git clone --depth 1 "$1" "$tmp/src"
    cmake -S "$tmp/src" -B "$tmp/build" -DCMAKE_INSTALL_PREFIX=/usr -DCMAKE_BUILD_TYPE=Release
    cmake --build "$tmp/build" -j"$(nproc)"
    sudo cmake --install "$tmp/build"
    rm -rf "$tmp"
}

if [[ ${1-} != --no-pkgs ]]; then
    echo ":: Official packages"
    sudo pacman -S --needed "${PKGS[@]}"

    aur=()
    for p in "${MAYBE_AUR[@]}"; do
        if pacman -Si "$p" &>/dev/null; then
            sudo pacman -S --needed "$p"
        else
            aur+=("$p")
        fi
    done
    helper=$(command -v paru || command -v yay || true)
    if [[ ${#aur[@]} -gt 0 && -z $helper ]]; then
        echo ":: Installing yay for the AUR packages"
        tmp=$(mktemp -d)
        git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
        (cd "$tmp/yay-bin" && makepkg -si --noconfirm)
        rm -rf "$tmp"
        helper=$(command -v yay || true)
    fi
    if [[ ${#aur[@]} -gt 0 && -n $helper ]]; then
        echo ":: AUR (${helper##*/}) : ${aur[*]}"
        "$helper" -S --needed "${aur[@]}"
    elif [[ ${#aur[@]} -gt 0 ]]; then
        echo ":: No paru/yay: building from source where possible"
        for p in "${aur[@]}"; do
            case $p in
                blesh-git)
                    tmp=$(mktemp -d)
                    git clone --recursive --depth 1 --shallow-submodules https://github.com/akinomyoga/ble.sh.git "$tmp/ble.sh"
                    make -C "$tmp/ble.sh" install PREFIX=~/.local
                    rm -rf "$tmp" ;;
                kwin-effects-glass-git)          build_cmake https://github.com/4v3ngR/kwin-effects-glass.git ;;
                kwin-effect-rounded-corners-git) build_cmake https://github.com/matinlotfali/KDE-Rounded-Corners.git ;;
                *) echo "   skipped $p (install paru or yay to get it)" ;;
            esac
        done
    fi

    echo ":: Flatpaks"
    flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install --user -y --noninteractive flathub "${FLATPAKS[@]}"
fi

echo ":: Dynamic island"
tmp=$(mktemp -d)
cmake -S "$HERE/src/dynamic-island" -B "$tmp" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$tmp" -j"$(nproc)"
install -Dm755 "$tmp/dynamic-island" ~/.local/bin/dynamic-island
rm -rf "$tmp"

# plasmashell rewrites its config when it quits: stop it while copying
shell_was_running=false
if systemctl --user is-active -q plasma-plasmashell 2>/dev/null; then
    shell_was_running=true
    systemctl --user stop plasma-plasmashell
fi

copy_file() {  # copy_file <src> <dest> <backup-relative-path>
    local src=$1 dest=$2 rel=$3
    if [[ -e $dest ]] && ! cmp -s "$src" "$dest"; then
        mkdir -p "$BACKUP/$(dirname "$rel")"
        cp -a "$dest" "$BACKUP/$rel"
    fi
    mkdir -p "$(dirname "$dest")"
    cp "$src" "$dest"
    # rewrite hardcoded paths for this user's home
    if [[ $HOME != "$SRC_HOME" ]] && grep -qI "$SRC_HOME" "$dest" 2>/dev/null; then
        sed -i "s|$SRC_HOME|$HOME|g" "$dest"
    fi
}

echo ":: Files (backup in $BACKUP)"
cd "$HERE/home"
find . -type f -print0 | while IFS= read -r -d '' f; do
    rel=${f#./}
    copy_file "$f" ~/"$rel" "$rel"
done
find . -type l -print0 | while IFS= read -r -d '' f; do  # icon theme symlinks
    mkdir -p "$(dirname ~/"${f#./}")"
    cp -P --remove-destination "$f" ~/"${f#./}"
done
chmod +x ~/.local/bin/{cc-keep-awake,fedorafetch,transfetch,claude-lock,tahoe-topbar,quicklook,splash-wallpaper-sync}

# Yakuake autostarts as a flatpak; fall back to the pacman build
if ! flatpak info org.kde.yakuake &>/dev/null && command -v yakuake >/dev/null; then
    sed -i 's|^Exec=.*|Exec=yakuake|; /^X-Flatpak=/d' ~/.config/autostart/org.kde.yakuake.desktop
fi

echo ":: Zen browser theme"
zen_profile=""
if [[ -f ~/.config/zen/profiles.ini ]]; then
    zen_profile=$(awk -F= '/^\[Install/{f=1} f&&/^Default=/{print $2; exit}' ~/.config/zen/profiles.ini)
fi
if [[ -n $zen_profile && -d ~/.config/zen/$zen_profile ]]; then
    for f in user.js zen-themes.json; do
        copy_file "$HERE/zen/$f" ~/.config/zen/"$zen_profile/$f" ".config/zen/$zen_profile/$f"
    done
    mkdir -p ~/.config/zen/"$zen_profile"
    cp -r "$HERE/zen/chrome" ~/.config/zen/"$zen_profile"/
    echo "   applied to profile $zen_profile (restart Zen)"
else
    echo "   no Zen profile yet: open Zen once, close it, then run ./install.sh --no-pkgs again"
fi

echo ":: Steam Liquid Glass"
mkdir -p ~/.local/share
rm -rf ~/.local/share/steam-liquid-glass
cp -r "$HERE/steam-liquid-glass" ~/.local/share/steam-liquid-glass
if ! ~/.local/share/steam-liquid-glass/install.sh; then
    echo "   Steam not found yet: start Steam once, then run ~/.local/share/steam-liquid-glass/install.sh"
fi

# Apple Color Emoji is over GitHub's 100 MB file limit, so it lives in the repo's "fonts" release.
emoji=~/.local/share/fonts/AppleColorEmoji/AppleColorEmoji.ttf
if [[ ! -f $emoji ]] && command -v gh >/dev/null; then
    mkdir -p "$(dirname "$emoji")"
    gh release download fonts -R hugobazl/dotfiles-plasma -p AppleColorEmoji.ttf -D "$(dirname "$emoji")" \
        || echo "   Couldn't download Apple Color Emoji (run 'gh auth login' first, then rerun)."
fi
fc-cache -f >/dev/null 2>&1 || true
command -v tldr >/dev/null && tldr --update >/dev/null 2>&1 || true
~/.local/bin/splash-wallpaper-sync || true
systemctl --user daemon-reload
systemctl --user enable --now splash-wallpaper-sync.path >/dev/null 2>&1 || true
systemctl --user enable cs2-mode-fix.service cs2-resolution-watch.service >/dev/null 2>&1 || true
$shell_was_running && systemctl --user start plasma-plasmashell

echo ":: Done. Log out and back in to load everything (KWin, effects, island)."
