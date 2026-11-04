"""Resolve Steam's hashed CSS-module class names from the steamui webpack bundles.

Steam ships class maps like {RootMenuBar:"_1Ky59qmywxOUtNcI1cgmkX",...}. Hashes change with
client updates, so the theme is written against friendly names and resolved at inject time.
"""
import json
import os
import re
from collections import defaultdict

PAIR = re.compile(r'([A-Za-z_$][\w$-]*|"[^"]+"):"([A-Za-z_][A-Za-z0-9_-]{18,24})"')
# A class-map object is a run of several such pairs; requiring runs avoids random strings.
RUN = re.compile(r'\{(?:\s*(?:[A-Za-z_$][\w$-]*|"[^"]+"):"[^"]*",){2,}[^{}]*\}')
CACHE = os.path.expanduser("~/.cache/steam-liquid-glass/classmaps-v2.json")


def _hashlike(s):
    return any(c.isupper() for c in s) and any(c.islower() for c in s) and any(c.isdigit() for c in s)


def build(steamui_dir):
    stamp = max(os.path.getmtime(os.path.join(steamui_dir, f))
                for f in os.listdir(steamui_dir) if f.endswith(".js"))
    try:
        with open(CACHE) as f:
            cached = json.load(f)
        if cached["stamp"] == stamp and cached["dir"] == steamui_dir:
            return cached["map"]
    except (OSError, ValueError, KeyError):
        pass
    maps = []
    for fname in os.listdir(steamui_dir):
        if not fname.endswith(".js"):
            continue
        with open(os.path.join(steamui_dir, fname), encoding="utf-8", errors="replace") as f:
            src = f.read()
        for run in RUN.finditer(src):
            m = {key.strip('"'): val for key, val in PAIR.findall(run.group(0)) if _hashlike(val)}
            if m and m not in maps:
                maps.append(m)
    result = maps
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with open(CACHE, "w") as f:
        json.dump({"stamp": stamp, "dir": steamui_dir, "map": result}, f)
    return result


def reverse(maps):
    rev = defaultdict(set)
    for m in maps:
        for name, h in m.items():
            rev[h].add(name)
    return rev


def lookup(maps, name, *siblings):
    """Hashes for `name`, restricted to class maps that also define every sibling key."""
    return sorted({m[name] for m in maps if name in m and all(s in m for s in siblings)})


TOKEN = re.compile(r"\{\{([A-Za-z_$][\w$-]*)((?:~[A-Za-z_$][\w$-]*)*)\}\}")


def resolve_css(css, maps, missing=None):
    """Replace {{Name}} / {{Name~Sibling~...}} with the matching hashed class selector.

    Unknown names become a never-matching class so one stale rule can't break the sheet."""
    def sub(m):
        siblings = [s for s in m.group(2).split("~") if s]
        hashes = lookup(maps, m.group(1), *siblings)
        if not hashes:
            if missing is not None:
                missing.add(m.group(0))
            return ".lg-unresolved"
        if len(hashes) == 1:
            return "." + hashes[0]
        return ":is(" + ",".join("." + h for h in hashes) + ")"
    return TOKEN.sub(sub, css)
