#!/bin/bash
# Reads or changes which system tray entries are pinned (always shown) or hidden.
#   traypins.sh get          -> {"hidden":[...],"shown":[...],"items":[{id,title,icon}]}
#   traypins.sh pin ID       -> move ID to shownItems
#   traypins.sh unpin ID     -> move ID to hiddenItems
mode="$1"; id="${2//\'/}"
case "$mode" in
    get) action='' ;;
    pin) action="move('$id', true);" ;;
    unpin) action="move('$id', false);" ;;
    *) exit 1 ;;
esac
# apps currently showing a tray icon, as JSON objects {id,title,icon}
items=""
for item in $(qdbus6 org.kde.StatusNotifierWatcher /StatusNotifierWatcher org.freedesktop.DBus.Properties.Get org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems 2>/dev/null); do
    svc="${item%%/*}"; path="/${item#*/}"
    # dbus-send rather than qdbus6: Electron apps (Discord, TIDAL) don't support introspection
    prop() { dbus-send --session --print-reply=literal --dest="$svc" "$path" org.freedesktop.DBus.Properties.Get string:org.kde.StatusNotifierItem string:"$1" 2>/dev/null | sed -E '1s/^ *variant +//; s/^ +//'; }
    iid="$(prop Id)"; [ -z "$iid" ] && continue
    items+="$(python3 -I -c 'import json,sys; print(json.dumps({"id":sys.argv[1],"title":sys.argv[2] or sys.argv[1],"icon":sys.argv[3]}))' "$iid" "$(prop Title)" "$(prop IconName)"),"
done
items="[${items%,}]"

exec qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "
var out = {hidden: [], shown: []};
panels().forEach(function (p) { p.widgets('org.kde.plasma.systemtray').forEach(function (w) {
    w.currentConfigGroup = ['General'];
    function list(k) { var v = w.readConfig(k); if (!v) return []; return (typeof v === 'string' ? v.split(',') : v).filter(function (x) { return x; }); }
    function move(id, pin) {
        var hidden = list('hiddenItems').filter(function (x) { return x !== id; });
        var shown = list('shownItems').filter(function (x) { return x !== id; });
        if (pin) shown.push(id); else hidden.push(id);
        w.writeConfig('hiddenItems', hidden);
        w.writeConfig('shownItems', shown);
        w.reloadConfig();
    }
    $action
    out = {hidden: list('hiddenItems'), shown: list('shownItems')};
}); });
out.items = $items;
print(JSON.stringify(out));"
