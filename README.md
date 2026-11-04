# azel's dotfiles: macOS Tahoe look on Arch + KDE Plasma 6

Liquid-glass macOS Tahoe desktop with a custom top bar, dock, dynamic island, Stage Manager and
Quick Look, a trans-themed terminal, and glass themes for Zen, Steam and Discord.
Exported 2026-11-04 from the main PC (Plasma 6.8). Rebuild from the live system with `./.export.sh`.

## Install

On a fresh Arch install with `plasma-meta`, log into a Plasma **Wayland** session, then:

```bash
gh auth login
gh repo clone hugobazl/dotfiles-plasma && cd dotfiles-plasma
./install.sh            # packages + KWin effects + dynamic island + files
./install.sh --no-pkgs  # files and the dynamic island only
```

Then **log out and back in**. Any file it replaces is backed up to `~/.dotfiles-backup-<date>/`.
AUR packages go through `paru` or `yay`. If neither is installed, the script installs `yay-bin` first.

**Zen and Steam need to have run once** before their themes can be applied. If the installer
says it couldn't find them, open Zen and Steam once, close them, and run `./install.sh --no-pkgs` again.

## What's inside

### Desktop
| Piece | Where |
|---|---|
| Top bar (Apple menu, app name, global menu, notch, Spotlight, Control Center, clock) | `org.zoe.*` plasmoids, layout in `plasma-org.kde.plasma.desktop-appletsrc`, tinted with Panel Colorizer |
| Transparent Tahoe-style bar | `.local/bin/tahoe-topbar` + `plasma-plasmashell.service.d/` |
| Dock (left-aligned, icons-only with name labels, gaps, dividers, drop-to-pin spacer) + Launchpad | `org.azel.dock*` plasmoids, effect `.local/share/kwin-wayland/effects/launchpad` |
| System tray pins | `org.azel.traypins` |
| Stage Manager (Meta+Ctrl+S), squash/grow animation, center-drag resize | `.local/share/kwin/scripts/`, `.local/share/kwin/effects/stagefly` |
| Ask Claude and system stats glass widgets | `org.zoe.askclaude`, `org.zoe.sysstats` |
| Control Center "Keep Awake" toggle | `.local/bin/cc-keep-awake` |
| Dynamic island | source in `src/dynamic-island` (built at install), QML in `.local/share/dynamic-island` |
| Quick Look for Dolphin (right-click → Quick Look) | `.local/bin/quicklook`, `.local/share/quicklook`, `.local/share/kio/servicemenus` |
| Arch blur splash screen that follows your wallpaper | look-and-feel `org.azel.archsplash`, `splash-wallpaper-sync` + its systemd path unit |
| Glass + rounded corners, translucent settings apps | `kwin-effects-glass-git`, `kwin-effect-rounded-corners-git`; settings in `kwinrc`, `kwinrulesrc` |
| MacTahoe theme (global, Plasma, window deco, colors, icons, cursors, GTK, Kvantum, wallpapers) | `.local/share/…`, `.themes`, `.config/Kvantum`, `.config/gtk-*` |
| Current wallpaper (wallhaven, via waywallen) | `.local/share/waywallen/remote/wallhaven`, `.config/waywallen` |
| Shortcuts and KDE settings | `kglobalshortcutsrc`, `kdeglobals`, `krunnerrc`, `breezerc`, … |
| Apple Color Emoji font | `.local/share/fonts/AppleColorEmoji` |

### Apps
| Piece | Where |
|---|---|
| Zen browser Liquid Glass (userChrome, Zen mods, GPU rendering prefs) | `zen/`, copied into your default Zen profile |
| Steam Liquid Glass (no Millennium needed) | `steam-liquid-glass/`, installed to `~/.local/share/steam-liquid-glass` as a user service |
| Discord Liquid Glass | `.config/Vencord/` (install Vencord first: `sh -c "$(curl -sS https://raw.githubusercontent.com/Vendicated/VencordInstaller/main/install.sh)"`) |

### Terminal
`.bashrc`, `.bashrc.d/`, `.blerc` (ble.sh autosuggestions), `starship.toml`, Konsole and Yakuake
(flatpak) with the TransNight/Tahoe profiles, Yakuake on F12 at login, fzf, zoxide, eza, bat, atuin, yazi,
cava, lazygit, `fedorafetch` (3D spinning trans flag on open), `transfetch`, `claude-lock`.

## After installing

- **Ask Claude** needs Claude Code: `curl -fsSL https://claude.ai/install.sh | bash`, then `claude` to log in.
- **claude-lock** asks for a password before `claude` starts. No password ships with this;
  run `claude-lock set` to pick one, or delete `~/.bashrc.d/claude-lock.sh` if you don't want it.
- **Display layout, scaling, refresh rate, keyboard layout, mouse settings** aren't included. Set them in System Settings.
- **System stats**: fan and battery readings depend on your hardware and may stay at 0.
- **KWin effects** can vanish after a Plasma update. Reinstall `kwin-effects-glass-git` and
  `kwin-effect-rounded-corners-git` (or rerun `./install.sh`).
- **Zen extensions** aren't copied (uBlock Origin, SponsorBlock, Proton Pass, NordVPN). Sign in or add them again.
- **Other apps from the main PC**, if you want them:
  `sudo pacman -S steam discord firefox` and
  `flatpak install flathub com.mastermindzh.tidal-hifi com.usebottles.bottles org.vinegarhq.Sober`.

## Extras (not installed automatically)

- `extras/system/plasmalogin.conf`: black login screen background. Goes in `/etc/plasmalogin.conf`.

## Personal extras (this backup)

- **CS2 stretched setup**: `.local/bin/cs2-resolution-watch`, `.local/bin/cs2-mode-fix` and their user services (enabled by `install.sh`), plus the `cs2-no-minimize` KWin rule and the Stage Manager live tile for CS2.
- **Audio**: EasyEffects EQ for the Sennheiser HD 560S in `.config/easyeffects/db`.
- **Apple Color Emoji** (111 MB) is too big for a normal git file. It's attached to the `fonts` release of this repo, and `install.sh` downloads it with `gh`.
