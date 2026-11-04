#!/usr/bin/env python3
"""Liquid Glass for Steam: injector.

Keeps the theme loaded in the Steam client by evaluating it in Steam's SharedJSContext
over the CEF remote-debugging port. Re-injects after Steam restarts or reloads its UI,
and hot-reloads whenever a file in theme/ changes.

    injector.py            run as a daemon (what the systemd unit does)
    injector.py --once     inject once and exit
    injector.py --remove   strip the theme from the running client
    injector.py --check    report class names the theme references that Steam lacks

The Store and Community pages are separate browser targets that load Valve's site;
theme/web.css and theme/web.js are kept registered in each of those as well.
"""
import argparse
import hashlib
import json
import os
import sys
import time
from urllib.parse import urlparse

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import cdp  # noqa: E402
import classmap  # noqa: E402

THEME = os.path.join(HERE, "theme")
STEAM_DIRS = [
    "~/.var/app/com.valvesoftware.Steam/.local/share/Steam",
    "~/.local/share/Steam",
    "~/.steam/steam",
]


def log(*a):
    print(time.strftime("[%H:%M:%S]"), *a, flush=True)


def find_steam(override=None):
    for d in ([override] if override else STEAM_DIRS):
        d = os.path.realpath(os.path.expanduser(d))
        if os.path.isdir(os.path.join(d, "steamui")):
            return d
    sys.exit("Steam install not found; pass --steam-dir")


def theme_stamp():
    return tuple(sorted((f, os.path.getmtime(os.path.join(THEME, f))) for f in os.listdir(THEME)))


def build_payload(steam_dir):
    maps = classmap.build(os.path.join(steam_dir, "steamui"))
    missing = set()
    with open(os.path.join(THEME, "liquid-glass.css")) as f:
        css = classmap.resolve_css(f.read(), maps, missing)
    with open(os.path.join(THEME, "liquid-glass.js")) as f:
        js = classmap.resolve_css(f.read(), maps, missing).strip().rstrip(";")
    with open(os.path.join(THEME, "config.json")) as f:
        config = json.load(f)
    version = hashlib.sha1((css + js + json.dumps(config, sort_keys=True)).encode()).hexdigest()[:10]
    payload = f"{js}({json.dumps(css)}, {json.dumps(config)}, {json.dumps(version)})"
    return payload, version, missing


class WebTheme:
    """The Store/Community theme, built once per theme change."""

    def __init__(self):
        with open(os.path.join(THEME, "web.css")) as f:
            self.css = f.read()
        with open(os.path.join(THEME, "web.js")) as f:
            self.js = f.read().strip().rstrip(";")
        with open(os.path.join(THEME, "config.json")) as f:
            self.config = json.load(f)
        self.version = hashlib.sha1((self.css + self.js + json.dumps(self.config, sort_keys=True))
                                    .encode()).hexdigest()[:10]

    def payload(self, palette):
        return (f"{self.js}({json.dumps(self.css)}, {json.dumps(palette)}, "
                f"{json.dumps(self.config)}, {json.dumps(self.version)})")


WEB_HOSTS = ("store.steampowered.com", "steamcommunity.com", "help.steampowered.com",
             "checkout.steampowered.com")
WEB_CURRENT = "(window.__lgWeb && window.__lgWeb.version) || null"
CLIENT_PALETTE = "(window.__liquidGlass && window.__liquidGlass.palette) || null"


def is_web_target(t):
    return (t.get("type") == "page" and t.get("webSocketDebuggerUrl")
            and urlparse(t.get("url", "")).hostname in WEB_HOSTS)


class WebViews:
    """Holds a DevTools session per Store/Community target.

    The theme is registered with Page.addScriptToEvaluateOnNewDocument, which only lives
    as long as the session, so sessions stay open; it then runs before Valve's scripts on
    every navigation instead of flashing in after the page has painted."""

    def __init__(self):
        self.sessions = {}  # target id -> {"cdp", "script", "key"}

    def _drop(self, tid):
        s = self.sessions.pop(tid, None)
        if s:
            s["cdp"].close()

    def close(self):
        for tid in list(self.sessions):
            self._drop(tid)

    def sync(self, web, palette, targets):
        live = {t["id"]: t for t in targets if is_web_target(t)}
        for tid in list(self.sessions):
            if tid not in live:
                self._drop(tid)
        key = (web.version, json.dumps(palette))
        applied = []
        for tid, t in live.items():
            s = self.sessions.get(tid)
            try:
                if s is None:
                    s = self.sessions[tid] = {"cdp": cdp.CDP(t["webSocketDebuggerUrl"]), "script": None, "key": None}
                    # Steam's CEF only runs new-document scripts with the Page domain on.
                    s["cdp"].call("Page.enable")
                c = s["cdp"]
                if s["key"] != key:
                    payload = web.payload(palette)
                    if s["script"]:
                        c.call("Page.removeScriptToEvaluateOnNewDocument", identifier=s["script"])
                    s["script"] = c.call("Page.addScriptToEvaluateOnNewDocument", source=payload)["identifier"]
                    if s["key"] and s["key"][0] == web.version and c.eval(WEB_CURRENT) == web.version:
                        c.eval(f"window.__lgWeb.setPalette({json.dumps(palette)})")
                    else:
                        applied.append(c.eval(payload))
                    s["key"] = key
                elif c.eval(WEB_CURRENT) != web.version:
                    applied.append(c.eval(web.payload(palette)))
            except (OSError, ConnectionError, RuntimeError, ValueError, KeyError):
                self._drop(tid)
        return applied


WEB_ART = "(window.__lgWeb && window.__lgWeb.profileArt && window.__lgWeb.profileArt()) || null"


class ArtRelay:
    """Continues the visible page's profile background into the client's top bar.

    Each step asks the web views for their background, hands it to the client theme
    (which draws its copy and returns the shared "cover" geometry), and gives that
    geometry back to the page whenever the page's placement differs. Holds one
    SharedJSContext session, since it runs several times a second."""

    def __init__(self):
        self.ctx = None
        self.active = False

    def close(self):
        if self.ctx:
            self.ctx.close()
        self.ctx = None

    def step(self, webviews):
        info = src = None
        for sess in list(webviews.sessions.values()):
            try:
                found = sess["cdp"].eval(WEB_ART)
            except (OSError, ConnectionError, RuntimeError, ValueError):
                continue
            if found:
                info, src = found, sess
                break
        if not info and not self.active:
            return
        try:
            if self.ctx is None:
                self.ctx = shared_context()
                if self.ctx is None:
                    return
            geom = self.ctx.eval(f"window.__liquidGlass && window.__liquidGlass.setTopArt "
                                 f"? window.__liquidGlass.setTopArt({json.dumps(info)}) : null")
        except (OSError, ConnectionError, RuntimeError, ValueError):
            self.close()
            return
        self.active = bool(info)
        if src and geom and json.dumps(geom, separators=(",", ":")) != info.get("placed"):
            try:
                src["cdp"].eval(f"window.__lgWeb.placeArt({json.dumps(geom, separators=(',', ':'))})")
            except (OSError, ConnectionError, RuntimeError, ValueError):
                pass


def wait_for_new_webview(webviews, timeout, step=0.25, art=None):
    """Sleep up to `timeout`, returning early when a Store/Community view opens, so its
    first page is themed within a frame or two of loading instead of up to a tick later."""
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        time.sleep(step)
        if art:
            art.step(webviews)
        try:
            if any(is_web_target(t) and t["id"] not in webviews.sessions for t in cdp.targets()):
                return
        except OSError:
            return


def client_palette():
    ctx = shared_context()
    if ctx is None:
        return None
    try:
        return ctx.eval(CLIENT_PALETTE)
    finally:
        ctx.close()


def shared_context():
    for t in cdp.targets():
        if t.get("title") == "SharedJSContext" and t.get("webSocketDebuggerUrl"):
            return cdp.CDP(t["webSocketDebuggerUrl"])
    return None


READY = "typeof g_PopupManager === 'object' && [...g_PopupManager.GetPopups()].length > 0"
CURRENT = "(window.__liquidGlass && window.__liquidGlass.version) || null"


def inject(payload, version, force=False):
    """Returns a status string, or None when Steam isn't ready yet."""
    ctx = shared_context()
    if ctx is None:
        return None
    try:
        if not ctx.eval(READY):
            return None
        if not force and ctx.eval(CURRENT) == version:
            return "current"
        return ctx.eval(payload)
    finally:
        ctx.close()


def remove():
    ctx = shared_context()
    if ctx is None:
        return "Steam is not running with remote debugging enabled"
    try:
        return ctx.eval("window.__liquidGlass ? (window.__liquidGlass.remove(), 'removed') : 'not loaded'")
    finally:
        ctx.close()


def ensure_debug_flag(steam_dir):
    flag = os.path.join(steam_dir, ".cef-enable-remote-debugging")
    if not os.path.exists(flag):
        open(flag, "w").close()
        log(f"created {flag}; restart Steam once for it to take effect")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--once", action="store_true")
    ap.add_argument("--remove", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--steam-dir")
    ap.add_argument("--interval", type=float, default=2.0)
    args = ap.parse_args()

    steam_dir = find_steam(args.steam_dir)
    if args.remove:
        print(remove())
        return
    payload, version, missing = build_payload(steam_dir)
    if missing:
        log("unresolved class names (Steam may have renamed them):", ", ".join(sorted(missing)))
    if args.check:
        return
    ensure_debug_flag(steam_dir)

    if args.once:
        for _ in range(30):
            try:
                status = inject(payload, version, force=True)
            except (OSError, ConnectionError, RuntimeError) as e:
                status = None
                log("waiting:", e)
            if status:
                print(status)
                # Applies to pages open now; new navigations need the daemon's sessions.
                for msg in WebViews().sync(WebTheme(), client_palette(), cdp.targets()):
                    print(msg)
                return
            time.sleep(1)
        sys.exit("Steam UI not reachable on the debug port; is Steam running?")

    log(f"watching Steam at {steam_dir} (theme {version})")
    stamp, online = theme_stamp(), False
    web, webviews, art = WebTheme(), WebViews(), ArtRelay()
    while True:
        try:
            new_stamp = theme_stamp()
            if new_stamp != stamp:
                stamp = new_stamp
                payload, version, missing = build_payload(steam_dir)
                log(f"theme changed -> {version}" + (f" (unresolved: {', '.join(sorted(missing))})" if missing else ""))
                web = WebTheme()
            status = inject(payload, version)
            if status and status != "current":
                log(status)
            if not online and status:
                online = True
            if status:
                for msg in webviews.sync(web, client_palette(), cdp.targets()):
                    log(msg)
        except (OSError, ConnectionError) as e:
            if online:
                log("Steam went away:", e)
            online = False
            webviews.close()
            art.close()
        except (RuntimeError, ValueError) as e:
            log("injection error:", e)
        if online:
            wait_for_new_webview(webviews, args.interval, art=art)
        else:
            time.sleep(args.interval)


if __name__ == "__main__":
    main()
