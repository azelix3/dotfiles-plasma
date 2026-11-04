# Liquid Glass for Steam

A live, animated "liquid glass" theme for the Steam desktop client on Linux (Flatpak or native).
It needs no Millennium or other patcher.

## What it does

- **Glass surfaces.** The sidebar, top bar, play bar, dock, shelves, cards, dialogs and menus are
  translucent. They use backdrop blur and saturation, with specular rims and soft depth.
- **Real refraction.** The play bar, bottom dock and nav pill use SVG displacement maps generated
  per element. The background bends at their edges like a thick glass bevel.
- **Dynamic color.** The palette is pulled from the art of the game you're viewing or hovering.
  Accents, glows, menus and the ambient background all crossfade to match.
- **Ambient canvas.** A blurred copy of the current game's hero art sits under slowly drifting
  color fields and film grain, so the glass always has something to refract.
- **Liquid nav pill.** It springs between STORE / LIBRARY / COMMUNITY on hover and stretches as
  it moves.
- **Store and Community too.** Valve's web pages get the same glass panels, capsule buttons,
  ambient color canvas and palette as the client.
- **Motion.** Capsules tilt in 3D with a moving glare, and a cursor light follows the pointer
  across glass. Controls give a springy press, a ripple on click and a shimmer on Play. Menus pop
  in with spring-and-blur, and pages rise into place.

## Install

```sh
./install.sh
```

This installs a systemd user service that keeps the theme applied. It re-injects when Steam
restarts or updates, and hot-reloads when you edit anything in `theme/`. If Steam was running
before the first install, restart Steam once.

Try it without installing: `python3 injector.py --once`. Remove it from the running client with
`python3 injector.py --remove`. Uninstall with `./uninstall.sh`.

## Configure

Edit `theme/config.json`. Changes apply live.

| key            | default | effect                                                       |
|----------------|---------|--------------------------------------------------------------|
| `motion`       | `true`  | all animations (drift, springs, ripples, shimmer)            |
| `blur`         | `true`  | backdrop blur on glass; `false` is much lighter on weak GPUs |
| `refraction`   | `true`  | SVG lens refraction on the play bar, dock and nav pill       |
| `pointerLight` | `true`  | cursor-following light on glass                              |
| `tilt`         | `true`  | 3D tilt + glare on game capsules                             |
| `dynamicColor` | `true`  | palette follows game art                                     |
| `accent`       | `null`  | force an accent color, e.g. `"#7aa2ff"`                      |
| `palette`      | `null`  | force all four colors, e.g. `["#4f7cff","#a24dff","#19c6d1","#ff6a4d"]` |

If the UI stutters, set `refraction` to `false` first and then `blur`.

## How it works

Steam's UI is Chromium (CEF). With `.cef-enable-remote-debugging` present in the Steam directory,
Steam exposes the DevTools protocol on `127.0.0.1:8080`. `injector.py` evaluates
`theme/liquid-glass.js` in Steam's `SharedJSContext`, which owns every window through
`g_PopupManager`. The script styles existing windows and hooks popup creation, so menus and
dialogs are themed the moment they open.

Steam's CSS class names are hashed and change with client updates. The theme refers to them by
their source names, such as `{{SuperNavMenu}}`. `classmap.py` resolves those names from the
`steamui` bundles at inject time, so most Steam updates need no theme changes. To see whether an
update renamed anything:

```sh
python3 injector.py --check
```

**Security note:** the debug port is bound to localhost only. While it is enabled, any local
process can script the Steam UI. This is the same trade-off as Millennium/SFP. `./uninstall.sh`
removes the flag.

The Store and Community pages are separate browser targets that load Valve's site. The injector
keeps a DevTools session open to each and registers `theme/web.js` as a new-document script, so
`theme/web.css` is in place before Valve's own scripts run on every navigation. The stylesheet is
adopted rather than inserted, so the site's CSP doesn't block it. The client's live palette is
relayed into those pages whenever it changes. Valve's React components use hashed classes that the
classmap can't resolve, so `web.js` recognizes them by their computed colors and tags them
(`.lg-btn`, `.lg-pct`, `.lg-blue`, ...) for `web.css` to style.
