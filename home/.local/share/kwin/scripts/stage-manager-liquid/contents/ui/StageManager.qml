import QtQuick
import QtQuick.Window as QQW
import org.kde.kwin
import org.kde.kirigami as Kirigami
import "zones.js" as Zones

QQW.Window {
    id: root

    // ToolTip type keeps the glass effect from framing the strip
    flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    color: "transparent"
    x: area.x
    y: area.y + (area.height - height) / 2
    width: stripWidth
    height: Math.max(1, strip.column.implicitHeight + 40)
    // only exists while shown, so it never eats clicks meant for the stage window
    visible: strip.shown
    // KWin closes popup-type windows on outside clicks; restore the binding when that happens
    onVisibleChanged: if (!visible) Qt.callLater(() => root.visible = Qt.binding(() => strip.shown))

    property bool active: true
    property var stage: null        // the window currently on stage
    property var group: []          // every window sharing the stage (side by side), stage included
    // sets of windows we minimized, most recent first; each set is one strip tile, front window first.
    // arrays read back from a var property may be copies, so sets are told apart by index, never identity
    property var staged: []
    property var dragWindow: null   // strip tile being dragged onto the stage
    readonly property bool dragging: dragWindow !== null
    property bool working: false
    // closed windows linger in stackingOrder during their close animation; never stage those
    property var gone: []

    // ── drop-down console ──
    // while Yakuake (F12) is down the strip stays closed. Hidden, Yakuake's window is unmapped and
    // leaves the window list; minimized or slid up past the top of the screen also counts as closed.
    property bool consoleOpen: false
    property var consoles: []

    function isConsole(w) {
        const c = String(w.resourceClass).toLowerCase();
        return c === "yakuake" || c === "org.kde.yakuake";
    }

    function updateConsole() {
        consoles = Array.from(Workspace.stackingOrder).filter(w => isConsole(w) && !w.deleted && !gone.includes(w));
        consoleOpen = consoles.some(w => !w.minimized && !w.hidden
                                     && w.frameGeometry.y + w.frameGeometry.height > area.y + 4);
    }

    Instantiator {
        model: root.consoles
        delegate: Connections {
            required property var modelData
            target: modelData
            ignoreUnknownSignals: true
            function onFrameGeometryChanged() { root.updateConsole(); }
            function onMinimizedChanged() { root.updateConsole(); }
            function onHiddenChanged() { root.updateConsole(); }
        }
    }

    // ── live windows ──
    // a minimized window stops drawing, so its tile would show a frozen frame. Games listed here
    // are parked on a virtual desktop of their own instead: still rendering (live tile), but off
    // the current desktop, so nothing covers the screen and the island doesn't tuck away for them.
    // A fullscreen game can't be moved off the screen, and transparency also blanks its thumbnail.
    // CS2 also needs the "cs2-no-minimize" window rule, which stops SDL minimizing it on focus loss.
    readonly property var liveClasses: ["cs2"]
    property var parked: []         // [{ w, desktops }]: parked window and the desktops it goes back to
    property var parkDesktop: null  // created on demand, removed once nothing is parked

    function isLive(w) { return !!w && liveClasses.includes(String(w.resourceClass).toLowerCase()); }
    function parkIndex(w) { return parked.findIndex(p => p.w === w); }
    function hidden(w) { return w.minimized || parkIndex(w) >= 0; }

    function parkingDesktop() {
        if (parkDesktop && Array.from(Workspace.desktops).includes(parkDesktop)) return parkDesktop;
        Workspace.createDesktop(Workspace.desktops.length, "Parked");
        const all = Array.from(Workspace.desktops);
        parkDesktop = all[all.length - 1];
        return parkDesktop;
    }

    function dropParkingDesktop() {
        if (parked.length || !parkDesktop) return;
        const d = parkDesktop;
        parkDesktop = null;
        if (Array.from(Workspace.desktops).includes(d)) Workspace.removeDesktop(d);
    }

    function hide(w) {
        if (!isLive(w)) { w.minimized = true; return; }
        if (parkIndex(w) >= 0) return;
        parked = parked.concat([{ w: w, desktops: Array.from(w.desktops) }]);
        w.desktops = [parkingDesktop()];
        // KWin counts any desktop change as use: the parked game just became the most recently
        // used window, ahead of the one that took focus, so a single Alt+Tab would skip it. A
        // round trip through the parking desktop (invisible: it never leaves this one) puts the
        // focused window back on top, leaving the game next in line.
        const a = Workspace.activeWindow;
        if (a && a !== w && !a.onAllDesktops) {
            const ds = Array.from(a.desktops);
            a.desktops = ds.concat([parkDesktop]);
            a.desktops = ds;
        }
    }

    function show(w) {
        const i = parkIndex(w);
        if (i < 0) { if (w.minimized) w.minimized = false; return; }
        const home = parked[i].desktops.filter(d => Array.from(Workspace.desktops).includes(d));
        parked = parked.filter((e, j) => j !== i);
        w.desktops = home.length ? home : [Workspace.currentDesktop];
        // activated from elsewhere (alt-tab) KWin may have switched to the parking desktop first
        if (parkDesktop && Workspace.currentDesktop === parkDesktop) Workspace.currentDesktop = w.desktops[0];
        Qt.callLater(dropParkingDesktop);
        Qt.callLater(refreshTiles);
    }

    readonly property int stripWidth: 190
    readonly property int maxTiles: 5
    // smallest gap a dragged-in window gets fitted into
    readonly property int minZoneWidth: 360
    readonly property int minZoneHeight: 240
    // space between snapped windows, and between them and the screen edges
    readonly property int snapGap: 10
    readonly property rect area: Workspace.clientArea(KWin.MaximizeArea, Workspace.activeScreen, Workspace.currentDesktop)

    // fullscreen or fully maximized (maximizeMode 3) windows get the screen to themselves:
    // no strip, no edge peek, no minimizing the other windows
    // also checks the stage window, so focus moving to a popup or the island doesn't bring the strip back.
    // updated by hand: a binding on maximizeMode never re-evaluates after the window is maximized
    readonly property var focused: Workspace.activeWindow
    property bool bypass: false

    onFocusedChanged: updateBypass()
    onStageChanged: updateBypass()

    function big(w) {
        return !!w && (w.fullScreen || w.maximizeMode === 3);
    }

    function updateBypass() {
        bypass = big(focused) || (stage !== null && !hidden(stage) && big(stage));
    }

    // put the window back on stage once it leaves fullscreen or is restored
    function sizeChanged() {
        updateBypass();
        if (!bypass) setStage(focused);
    }

    // refreshed explicitly: a binding on w.minimized loops while setStage minimizes windows,
    // and QML then stops updating it, leaving closed windows in the strip
    property var tiles: []

    onStagedChanged: Qt.callLater(refreshTiles)

    function refreshTiles() {
        const live = Array.from(Workspace.stackingOrder);
        const st = staged;
        const pruned = st.map(s => s.filter(w => live.includes(w) && !gone.includes(w) && !w.deleted)).filter(s => s.length);
        if (pruned.length !== st.length || pruned.some((s, i) => s.length !== st[i].length)) staged = pruned;
        tiles = pruned.filter(s => s.some(w => hidden(w)) && onDesktop(s[0])).slice(0, maxTiles);
    }

    function eligible(w) {
        return w && w.normalWindow && !w.skipTaskbar && !w.specialWindow && !w.transient
            && !w.deleted && !gone.includes(w);
    }

    // a parked window counts as being on the desktops it was parked from
    function onDesktop(w) {
        const i = parkIndex(w);
        const ds = i >= 0 ? parked[i].desktops : Array.from(w.desktops);
        return w.onAllDesktops || ds.some(d => d.id === Workspace.currentDesktop.id);
    }

    function setStage(w) {
        // a parked game that gets focus (alt-tab, dock) comes straight back up
        if (w && parkIndex(w) >= 0) show(w);
        if (!active || working || !eligible(w)) return;
        // track it as the stage, but leave the other windows alone
        if (big(w)) { stage = w; return; }
        working = true;
        const here = x => eligible(x) && onDesktop(x) && x.output === w.output;
        const st = staged;
        const from = st.findIndex(s => s.includes(w));

        // a window already sharing the stage just takes focus; one from a set in the strip brings
        // the whole set back, like macOS; anything else gets the stage to itself
        let keep;
        if (group.includes(w)) keep = group.filter(x => x === w || (!hidden(x) && here(x)));
        else if (from >= 0) keep = [w].concat(st[from].filter(x => x !== w && here(x)));
        else keep = [w];
        for (const x of keep) if (hidden(x)) show(x);

        // what leaves the stage goes to the strip as one set, the window that had focus in front
        const outgoing = group.filter(x => !keep.includes(x) && !hidden(x) && here(x));
        outgoing.sort((a, b) => (b === stage) - (a === stage));
        let s = st.filter((e, i) => i !== from)
                  .map(e => e.filter(x => !keep.includes(x) && !outgoing.includes(x)))
                  .filter(e => e.length);
        // anything else left showing (opened behind the stage, say) gets a tile of its own
        for (const o of Workspace.stackingOrder) {
            if (keep.includes(o) || outgoing.includes(o) || !here(o) || hidden(o)) continue;
            s = s.map(e => e.filter(x => x !== o)).filter(e => e.length);
            s.unshift([o]);
            hide(o);
        }
        for (const o of outgoing) hide(o);
        if (outgoing.length) s.unshift(outgoing);

        stage = w;
        group = keep;
        staged = s;
        if (keep.length === 1) centerIfCovered(w);
        working = false;
    }

    // ── snap gaps ──
    // KWin's quick tiles (edge snapping) have no padding setting of their own and aren't reachable
    // except through a window snapped into one, so every window is watched for snapping; the first
    // snap on a screen pads all of that screen's quick tiles. Custom tiling (Meta+T) keeps its own padding.
    property var quickRoots: ({})   // output name -> KWin::QuickRootTile

    function learnTile(w) {
        const t = w.tile;
        const quick = t && t.parent && String(t.parent).startsWith("KWin::QuickRootTile") ? t.parent : null;
        if (!quick) return;
        quickRoots[w.output.name] = quick;
        if (quick.padding !== snapGap) quick.padding = snapGap;
        for (const c of quick.tiles) if (c.padding !== snapGap) c.padding = snapGap;
    }

    function watchTiles(w) {
        if (!w || !w.tileChanged) return;
        w.tileChanged.connect(() => root.learnTile(w));
        learnTile(w);
    }

    // the space a window takes up: its whole tile when snapped (the frame sits inside it, padded),
    // otherwise its frame
    function footprint(x) {
        const f = x.frameGeometry, t = x.tile;
        if (t) {
            const a = t.absoluteGeometry;
            if (f.x >= a.x - 2 && f.y >= a.y - 2 && f.x + f.width <= a.x + a.width + 2 && f.y + f.height <= a.y + a.height + 2)
                return a;
        }
        return f;
    }

    // where a window dragged out of the strip lands: the free space beside the windows already
    // on stage, snapped into KWin's matching tile when there is one, or, when there's no free
    // space, wherever it was dropped
    function placement(w, point) {
        const taken = group.filter(x => x !== w && !hidden(x)).map(footprint);
        const zone = Zones.freeZone(area, taken, point, minZoneWidth, minZoneHeight);
        if (zone) {
            const quick = quickRoots[w.output.name];
            const cells = quick ? Array.from(quick.tiles) : [];
            const i = Zones.matchCell(cells.map(c => c.absoluteGeometry), zone);
            const r = Zones.inset(area, i >= 0 ? cells[i].absoluteGeometry : zone, snapGap);
            r.tile = i >= 0 ? cells[i] : null;
            return r;
        }
        const g = w.frameGeometry;
        const clamp = (v, lo, hi) => Math.max(lo, Math.min(v, hi));
        return {
            x: clamp(point.x - g.width / 2, area.x, area.x + area.width - g.width),
            y: clamp(point.y - g.height / 2, area.y, area.y + area.height - g.height),
            width: g.width, height: g.height, tile: null
        };
    }

    // any window on stage reaching under the strip hides it until the pointer peeks at the edge.
    // updated by hand like bypass: bindings don't see window geometry changes
    property bool stripCovered: false
    onGroupChanged: updateCovered()
    onAreaChanged: updateCovered()

    function updateCovered() {
        stripCovered = group.some(w => !hidden(w)
                                  && w.frameGeometry.x < area.x + stripWidth
                                  && w.frameGeometry.x + w.frameGeometry.width > area.x);
    }

    Instantiator {
        model: root.group
        delegate: Connections {
            required property var modelData
            target: modelData
            ignoreUnknownSignals: true
            function onFrameGeometryChanged() { root.updateCovered(); }
            function onMinimizedChanged() { root.updateCovered(); }
        }
    }

    // dragging a set's tile takes its front window; the rest stay together in the strip
    function addToStage(w, point) {
        const r = placement(w, point);
        group = group.filter(x => !hidden(x) && x !== w).concat([w]);
        staged = staged.map(s => s.filter(x => x !== w)).filter(s => s.length);
        show(w);
        if (r.tile) r.tile.manage(w);
        else w.frameGeometry = Qt.rect(r.x, r.y, r.width, r.height);
        Workspace.activeWindow = w;
    }

    function finishDrag() {
        const w = dragWindow;
        dragWindow = null;
        if (w && !w.deleted && Workspace.cursorPos.x > area.x + stripWidth)
            addToStage(w, Workspace.cursorPos);
    }

    // slide a stage window out from under the strip when it fits beside it
    function centerIfCovered(w) {
        const g = w.frameGeometry;
        // a snapped window stays where it was snapped
        if (w.fullScreen || w.tile || g.x >= area.x + stripWidth) return;
        const free = area.width - stripWidth * 2;
        if (g.width > free) return;
        w.frameGeometry = Qt.rect(area.x + stripWidth + (area.width - stripWidth - g.width) / 2, g.y, g.width, g.height);
    }

    // a set comes back as it was left: every window in place, the front one focused
    function bring(set) {
        for (const w of set) show(w);
        Workspace.activeWindow = set[0];
    }


    function promoteNext() {
        refreshTiles();
        if (eligible(Workspace.activeWindow)) return;
        if (tiles.length) bring(tiles[0]);
    }

    function toggle() {
        active = !active;
        if (!active) {
            for (const s of staged) for (const w of s) show(w);
            staged = [];
            if (stage) Workspace.activeWindow = stage;
        } else if (eligible(Workspace.activeWindow)) {
            setStage(Workspace.activeWindow);
        }
    }

    Component.onCompleted: {
        for (const w of Workspace.stackingOrder) watchTiles(w);
        // the strip's sets don't survive a reload (or a new session): adopt windows that are
        // already minimized here, one tile each, most recently used first
        staged = Array.from(Workspace.stackingOrder)
            .filter(w => eligible(w) && w.minimized && onDesktop(w))
            .reverse()
            .map(w => [w]);
        if (eligible(Workspace.activeWindow)) setStage(Workspace.activeWindow);
        updateBypass();
        updateConsole();
    }

    Connections {
        target: Workspace
        function onWindowActivated(w) { root.setStage(w); }
        function onWindowAdded(w) { root.watchTiles(w); if (root.isConsole(w)) root.updateConsole(); }
        function onWindowRemoved(w) {
            root.gone = root.gone.concat([w]).slice(-50);
            if (root.isConsole(w)) root.updateConsole();
            root.parked = root.parked.filter(p => p.w !== w);
            Qt.callLater(root.dropParkingDesktop);
            root.staged = root.staged.map(s => s.filter(x => x !== w)).filter(s => s.length);
            root.group = root.group.filter(x => x !== w);
            if (w === root.dragWindow) root.dragWindow = null;
            if (w === root.stage) {
                // hand the stage to whatever is still beside it before pulling in a tile
                const rest = root.group.filter(x => !root.hidden(x));
                root.stage = rest.length ? rest[rest.length - 1] : null;
                if (!root.stage) Qt.callLater(root.promoteNext);
            }
        }
        function onCurrentDesktopChanged() { root.refreshTiles(); }
    }

    Connections {
        target: root.focused
        ignoreUnknownSignals: true
        function onFullScreenChanged() { root.sizeChanged(); }
        function onMaximizedChanged() { root.sizeChanged(); }
    }

    Connections {
        target: root.stage
        ignoreUnknownSignals: true
        function onFullScreenChanged() { root.updateBypass(); }
        function onMaximizedChanged() { root.updateBypass(); }
        function onMinimizedChanged() { root.updateBypass(); }
    }

    ShortcutHandler {
        name: "Toggle Stage Manager"
        text: "Toggle Stage Manager"
        sequence: "Meta+Ctrl+S"
        onActivated: root.toggle()
    }

    // shown only while a tile is dragged: where the window will land, and its thumbnail under the pointer.
    // the drag itself stays with the strip, so this never needs input
    QQW.Window {
        id: dropOverlay
        flags: Qt.ToolTip | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        color: "transparent"
        x: root.area.x
        y: root.area.y
        width: root.area.width
        height: root.area.height
        visible: root.dragging

        readonly property point cursor: Qt.point(Workspace.cursorPos.x - root.area.x, Workspace.cursorPos.y - root.area.y)
        readonly property bool overStage: Workspace.cursorPos.x > root.area.x + root.stripWidth
        readonly property var target: root.dragging && overStage ? root.placement(root.dragWindow, Workspace.cursorPos) : null

        // outlines the exact frame the window will get, gaps included
        Rectangle {
            visible: dropOverlay.target !== null
            x: dropOverlay.target ? dropOverlay.target.x - root.area.x : 0
            y: dropOverlay.target ? dropOverlay.target.y - root.area.y : 0
            width: dropOverlay.target ? dropOverlay.target.width : 0
            height: dropOverlay.target ? dropOverlay.target.height : 0
            radius: 16
            color: Qt.rgba(1, 1, 1, 0.10)
            border.color: Qt.rgba(1, 1, 1, 0.55)
            border.width: 2
            Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
        }

        WindowThumbnail {
            client: root.dragWindow
            width: 150
            height: 96
            x: dropOverlay.cursor.x - width / 2
            y: dropOverlay.cursor.y - height / 2
            opacity: 0.85
        }
    }

    Item {
        id: strip
        anchors.fill: parent
        property alias column: column

        readonly property bool covered: root.stripCovered
        readonly property bool peek: Workspace.cursorPos.x <= root.area.x + 4 || hover.hovered
        // stays out while a tile is dragged, or the drag would lose its window
        readonly property bool shown: root.active && !root.bypass && !root.consoleOpen && root.tiles.length > 0
                                      && (!covered || peek || root.dragging)

        HoverHandler { id: hover }

        Column {
            id: column
            x: strip.shown ? 0 : -root.stripWidth
            anchors.verticalCenter: parent.verticalCenter
            width: root.stripWidth
            spacing: 18
            opacity: strip.shown ? 1 : 0

            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 200 } }

            Repeater {
                model: root.tiles

                delegate: Item {
                    id: tile
                    required property var modelData
                    readonly property var set: modelData
                    readonly property var front: modelData[0]
                    width: root.stripWidth
                    height: 108

                    // drop the tile once its window is restored some other way (dock, alt-tab)
                    Connections {
                        target: tile.front
                        function onMinimizedChanged() { Qt.callLater(root.refreshTiles); }
                    }

                    Item {
                        id: card
                        anchors.centerIn: parent
                        width: 150
                        height: 96
                        opacity: root.dragWindow === tile.front ? 0.35 : 1
                        scale: tileMouse.containsMouse ? 1.07 : 1
                        Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                        // perspective tilt like macOS
                        transform: Rotation {
                            origin.x: 0
                            origin.y: card.height / 2
                            axis { x: 0; y: 1; z: 0 }
                            angle: tileMouse.containsMouse ? 0 : 14
                            Behavior on angle { NumberAnimation { duration: 180 } }
                        }

                        // a set shows up to three of its windows stacked, the front one on top
                        Repeater {
                            model: Math.min(tile.set.length, 3)
                            delegate: WindowThumbnail {
                                required property int index
                                client: tile.set[index]
                                width: card.width
                                height: card.height
                                x: index * 9
                                y: -index * 7
                                z: -index
                                scale: 1 - index * 0.08
                                opacity: 1 - index * 0.2
                            }
                        }

                        Kirigami.Icon {
                            z: 1
                            width: 34
                            height: 34
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: -8
                            anchors.bottomMargin: -8
                            source: tile.front.icon
                        }
                    }

                    // click swaps the stage over to this set; drag it onto the screen to add its
                    // front window beside the others
                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        preventStealing: true
                        cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        property point pressPos
                        property bool dragged: false
                        onPressed: mouse => { pressPos = Qt.point(mouse.x, mouse.y); dragged = false; }
                        onPositionChanged: mouse => {
                            if (pressed && !dragged && Math.hypot(mouse.x - pressPos.x, mouse.y - pressPos.y) > 8) {
                                dragged = true;
                                root.dragWindow = tile.front;
                            }
                        }
                        onReleased: if (dragged) root.finishDrag()
                        onCanceled: root.dragWindow = null
                        onClicked: if (!dragged) root.bring(tile.set)
                    }
                }
            }
        }
    }
}
