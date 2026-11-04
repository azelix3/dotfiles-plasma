#!/usr/bin/env bash
# Builds ~/dotfiles from the live system (keeps .git and this script).
set -euo pipefail
OUT=~/dotfiles
rm -rf "$OUT/home" "$OUT/extras" "$OUT/src" "$OUT/zen" "$OUT/steam-liquid-glass"; mkdir -p "$OUT/home" "$OUT/extras"

H=(
  .bashrc .bash_profile .blerc .bashrc.d .gtkrc-2.0 .themes
  .config/autostart .config/breezerc .config/cava .config/dolphinrc
  .config/gtk-3.0 .config/gtk-4.0 .config/gtkrc .config/xsettingsd
  .config/kdeglobals .config/kglobalshortcutsrc .config/konsolerc .config/krunnerrc
  .config/kscreenlockerrc .config/ksplashrc .config/Kvantum .config/kwinrc .config/kwinrulesrc
  .config/lazygit .config/plasmanotifyrc .config/plasma-org.kde.plasma.desktop-appletsrc
  .config/plasmarc .config/plasmashellrc .config/spectaclerc .config/starship.toml
  .config/yakuakerc .config/Vencord/settings .config/Vencord/themes
  .config/systemd/user/plasma-plasmashell.service.d
  ".config/systemd/user/app-dynamic\\x2disland@autostart.service.d"
  .config/systemd/user/splash-wallpaper-sync.path .config/systemd/user/splash-wallpaper-sync.service
  .local/bin/cc-keep-awake .local/bin/cs2-mode-fix .local/bin/cs2-resolution-watch
  .config/systemd/user/cs2-mode-fix.service .config/systemd/user/cs2-resolution-watch.service
  .config/easyeffects/db .local/bin/claude-lock .local/bin/fedorafetch .local/bin/quicklook
  .local/bin/splash-wallpaper-sync .local/bin/tahoe-topbar .local/bin/transfetch
  .local/share/aurorae .local/share/color-schemes .local/share/dynamic-island
  .local/share/fonts .local/share/icons .local/share/kio/servicemenus .local/share/konsole
  .local/share/kwin .local/share/kwin-wayland .local/share/plasma .local/share/quicklook
  .local/share/wallpapers .local/share/waywallen/remote/wallhaven
  .config/waywallen
  # flatpak Konsole/Yakuake keep their own copies of the profile
  .var/app/org.kde.konsole/config/konsolerc .var/app/org.kde.konsole/data/konsole
  .var/app/org.kde.yakuake/config/konsolerc .var/app/org.kde.yakuake/config/yakuakerc
  .var/app/org.kde.yakuake/data/konsole
)
cd ~
for p in "${H[@]}"; do
  [[ -e $p ]] || { echo "missing: $p" >&2; continue; }
  cp -a --parents "$p" "$OUT/home/"
done

# Zen: only the theme files, not the profile (cookies, logins)
Z=".config/zen/p9pr28ep.Default (release)-1"
mkdir -p "$OUT/zen"
cp -a "$Z/chrome" "$Z/user.js" "$Z/zen-themes.json" "$OUT/zen/"

# leftovers that shouldn't travel
find "$OUT/home" \( -name '*.bak' -o -name '*.bak-*' -o -name '*.laptop-bak' -o -name '__pycache__' \) -prune -exec rm -rf {} +
rm -rf "$OUT/home/.local/share/plasma/plasmoids/"*/contents/ui/*.bak* 2>/dev/null || true

# dynamic island source (also at github.com/hugobazl/dynamic-island)
mkdir -p "$OUT/src"; cp -a ~/dynamic-island/src "$OUT/src/dynamic-island"

# Steam Liquid Glass injector
mkdir -p "$OUT/extras"
cp -a ~/Downloads/steam-liquid-glass "$OUT/"; rm -rf "$OUT/steam-liquid-glass/__pycache__"

# login screen background
mkdir -p "$OUT/extras/system"
cp /etc/plasmalogin.conf "$OUT/extras/system/"


du -sh "$OUT"
