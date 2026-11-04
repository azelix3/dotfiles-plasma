import QtQuick
import QtQuick.Window
import QtQuick.Shapes
import org.kde.layershell as LayerShell
import org.kde.kirigami as Kirigami
import org.kde.plasma.private.mpris as Mpris
import org.kde.taskmanager as TaskManager
import org.kde.plasma.private.volume as PA

// Dynamic island: sits exactly over the panel's static notch (org.zoe.notch),
// shows a live activity while media plays and expands on hover.
Window {
    id: win

    // must match the panel thickness and org.zoe.notch's width
    readonly property real barHeight: 32
    readonly property real notchWidth: Kirigami.Units.gridUnit * 11

    readonly property real expandedWidth: Kirigami.Units.gridUnit * 25
    readonly property real volumeRowHeight: 34
    readonly property real expandedHeight: barHeight + Kirigami.Units.gridUnit * 8.5 + volumeRowHeight
    readonly property real activityWing: barHeight + 8

    readonly property int animDuration: 420
    readonly property real maxShoulder: 14
    // room around the island so the springy overshoot isn't clipped by the surface
    readonly property real pad: 24

    readonly property bool hovered: !hiddenUp && (islandHover.hovered || (revealed && triggerHover.hovered))
    property bool expanded: false

    // a maximized or fullscreen window tucks the island up off the screen; holding the
    // pointer on the top edge above it for holdDelay brings it back down, opened
    property bool tucked: false
    property bool revealed: false
    readonly property bool hiddenUp: tucked && !revealed
    readonly property int holdDelay: 450
    onTuckedChanged: if (!tucked) revealed = false
    onHiddenUpChanged: updateInputMask()

    readonly property var player: mpris.currentPlayer
    readonly property bool hasMedia: !!player && player.track !== ""
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing

    // body = the black part below the top edge, shoulders = concave flares into the top edge
    readonly property real collapsedWidth: hasMedia ? notchWidth + activityWing * 2 : notchWidth
    readonly property real bodyWidth: expanded ? expandedWidth : collapsedWidth
    readonly property real bodyHeight: expanded ? expandedHeight : barHeight
    // collapsed values match org.zoe.notch so the two line up exactly
    readonly property real shoulder: expanded ? maxShoulder : Math.round(barHeight * 0.22)
    readonly property real cornerRadius: expanded ? Kirigami.Units.gridUnit * 1.6 : barHeight * 0.3

    // Animate explicitly so the easing can depend on direction: growing gets a
    // springy overshoot, shrinking settles without undershoot (which would
    // otherwise briefly reveal the static panel notch underneath).
    function animateIsland() {
        const grow = bodyWidth + shoulder * 2 >= island.width;
        islandAnim.stop();
        islandAnim.easingType = grow ? Easing.OutBack : Easing.OutQuint;
        islandAnim.start();
    }
    onBodyWidthChanged: Qt.callLater(animateIsland)
    onExpandedChanged: Qt.callLater(fadeAll)
    onHasMediaChanged: { Qt.callLater(fadeAll); Qt.callLater(updateEqColors); }

    function fadeAll() {
        fades.stop();
        // opening: activity out at once, content in after the island has opened up a bit
        // closing: content out at once, activity back in once the island has mostly settled
        activityFade.to = !expanded && hasMedia ? 1 : 0;
        activityFade.duration = expanded ? 90 : 200;
        activityDelay.duration = expanded ? 0 : animDuration * 0.5;
        contentFade.to = expanded ? 1 : 0;
        contentFade.duration = expanded ? 220 : 110;
        contentScale.to = expanded ? 1 : 0.94;
        contentScale.duration = expanded ? 300 : 110;
        contentDelay.duration = expanded ? 120 : 0;
        fades.start();
    }
    ParallelAnimation {
        id: fades
        SequentialAnimation {
            PauseAnimation { id: activityDelay }
            NumberAnimation { id: activityFade; target: activity; property: "opacity"; easing.type: Easing.OutCubic }
        }
        SequentialAnimation {
            PauseAnimation { id: contentDelay }
            ParallelAnimation {
                NumberAnimation { id: contentFade; target: content; property: "opacity"; easing.type: Easing.OutCubic }
                NumberAnimation { id: contentScale; target: content; property: "scale"; easing.type: Easing.OutCubic }
            }
        }
    }
    onBodyHeightChanged: Qt.callLater(animateIsland)

    // The surface never resizes (that jitters on Wayland); clicks outside the
    // island fall through via the input mask, which follows the island.
    function updateInputMask() {
        if (typeof islandHelper === "undefined")
            return;
        if (hiddenUp)
            islandHelper.setInputRect(win, trigger.x, 0, trigger.width, trigger.height);
        else
            islandHelper.setInputRect(win, island.x, 0, island.width, island.height);
    }

    color: "transparent"
    flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus
    width: Math.ceil(expandedWidth + maxShoulder * 2 + pad * 2)
    height: Math.ceil(expandedHeight + pad)
    visible: false

    LayerShell.Window.scope: "dynamic-island"
    LayerShell.Window.layer: LayerShell.Window.LayerOverlay
    LayerShell.Window.anchors: LayerShell.Window.AnchorTop
    LayerShell.Window.exclusionZone: -1
    LayerShell.Window.keyboardInteractivity: LayerShell.Window.KeyboardInteractivityNone

    // layer-shell properties have to be in place before the surface is created
    Component.onCompleted: { visible = true; fadeAll(); updateInputMask(); }

    Mpris.Mpris2Model { id: mpris }

    // the player's own audio streams in the mixer; the volume slider drives these, since
    // players like Tidal reset their internal (MPRIS) volume on every new track
    PA.SinkInputModel { id: sinkInputs }
    Instantiator {
        id: streamList
        model: sinkInputs
        delegate: QtObject { readonly property var stream: model.PulseObject }
        onObjectAdded: Qt.callLater(win.updateMediaStreams)
        onObjectRemoved: Qt.callLater(win.updateMediaStreams)
    }
    property var mediaStreams: []
    readonly property string playerKey: player ? (player.desktopEntry || player.identity || "").toLowerCase() : ""
    onPlayerKeyChanged: Qt.callLater(updateMediaStreams)
    function updateMediaStreams() {
        const keys = player ? [player.desktopEntry, player.identity].filter(k => !!k).map(k => k.toLowerCase()) : [];
        const found = [];
        for (let i = 0; i < streamList.count; i++) {
            const s = streamList.objectAt(i) ? streamList.objectAt(i).stream : null;
            if (!s) continue;
            const p = s.properties || {};
            const names = [p["application.name"], p["application.process.binary"], p["pipewire.access.portal.app_id"], p["application.id"]]
                .filter(n => !!n).map(n => String(n).toLowerCase());
            if (names.some(n => keys.some(k => n === k || n.endsWith("." + k))))
                found.push(s);
        }
        const appeared = found.length > 0 && mediaStreams.length === 0;
        mediaStreams = found;
        // a level picked while the player had no stream (paused for a while) applies once it's back
        if (appeared && pendingLevel[playerKey] !== undefined) {
            setMediaVolume(pendingLevel[playerKey]);
            delete pendingLevel[playerKey];
        }
    }
    // last mixer level seen per player, shown while it has no stream
    property var streamLevels: ({})
    property var pendingLevel: ({})
    readonly property real mediaVolume: {
        if (mediaStreams.length > 0) {
            const s = mediaStreams[0];
            return s.muted ? 0 : Math.min(1, s.volume / 65536);
        }
        if (streamLevels[playerKey] !== undefined)
            return streamLevels[playerKey];
        return player ? Math.max(0, Math.min(1, player.volume)) : 0;
    }
    onMediaVolumeChanged: if (mediaStreams.length > 0) { streamLevels[playerKey] = mediaVolume; }
    function setMediaVolume(v) {
        if (mediaStreams.length > 0) {
            for (const s of mediaStreams) {
                s.volume = Math.round(v * 65536);
                if (v > 0 && s.muted) s.muted = false;
            }
        } else if (streamLevels[playerKey] !== undefined) {
            pendingLevel[playerKey] = v;
            streamLevels[playerKey] = v;
            streamLevelsChanged();
        } else if (player) {
            player.volume = v;
        }
    }

    // emitted by the ticker when the shown track changes: dir 1 = next, -1 = back to the previous, 0 = no animation
    signal trackSwapped(int dir)

    TaskManager.VirtualDesktopInfo { id: desktops }
    TaskManager.ActivityInfo { id: activities }
    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByScreen: true
        screenGeometry: Qt.rect(win.screen.virtualX, win.screen.virtualY, win.screen.width, win.screen.height)
        filterByVirtualDesktop: true
        virtualDesktop: desktops.currentDesktop
        filterByActivity: true
        activity: activities.currentActivity

        onDataChanged: Qt.callLater(win.updateTucked)
        onRowsInserted: Qt.callLater(win.updateTucked)
        onRowsRemoved: Qt.callLater(win.updateTucked)
        onModelReset: Qt.callLater(win.updateTucked)
    }
    function updateTucked() {
        for (let i = 0; i < tasks.count; i++) {
            const idx = tasks.index(i, 0);
            if (tasks.data(idx, TaskManager.AbstractTasksModel.IsMinimized))
                continue;
            if (tasks.data(idx, TaskManager.AbstractTasksModel.IsMaximized)
                    || tasks.data(idx, TaskManager.AbstractTasksModel.IsFullScreen)) {
                tucked = true;
                return;
            }
        }
        tucked = false;
    }

    property date now: new Date()

    // players only report position on seek/state changes, so interpolate between reports
    property real positionBase: 0
    property real positionStamp: 0
    readonly property real position: {
        if (!player) return 0;
        const p = playing ? positionBase + (now.getTime() - positionStamp) * 1000 * (player.rate || 1) : positionBase;
        return player.length > 0 ? Math.min(p, player.length) : p;
    }
    function syncPosition() {
        positionBase = player ? player.position : 0;
        positionStamp = Date.now();
    }
    onPlayerChanged: syncPosition()
    Connections {
        target: win.player
        ignoreUnknownSignals: true
        function onPositionChanged() { win.syncPosition(); }
        function onPlaybackStatusChanged() { win.player.updatePosition(); win.mediaPopup(); }
        function onTrackChanged() { progressGlide.restart(); win.player.updatePosition(); win.mediaPopup(); }
    }
    // jumps in the progress bar (new track, seek) glide instead of snapping; normal playback ticks stay direct
    Timer { id: progressGlide; interval: 800 }

    // media keys (play/pause, next, previous) or a new track: over a fullscreen window the
    // notch drops down for a few seconds, at the same size as on the desktop, then tucks away again
    property bool popupReady: false
    Timer { interval: 3000; running: true; onTriggered: win.popupReady = true }  // no popup for startup state
    function mediaPopup() {
        if (!popupReady || !hasMedia || expanded || !tucked) return;
        revealed = true;
        popupTimer.restart();
    }
    Timer {
        id: popupTimer; interval: 3500
        onTriggered: if (!win.hovered) win.revealed = false
    }

    Timer {
        interval: 1000; running: true; repeat: true
        onTriggered: win.now = new Date()
    }

    // visualiser colours picked from the album art: the two most prominent colours that are
    // vivid enough to read on black, lifted to a readable brightness; white without art,
    // with nothing playing, or when the cover has no real colour (black and white art)
    Kirigami.ImageColors { id: coverColors; source: thumb }
    // while the next cover is still loading the previous colours stay, then they blend over
    property var eqTarget: [Qt.color("white"), Qt.color("white")]
    property color eqA: eqTarget[0]
    property color eqB: eqTarget[1]
    Behavior on eqA { ColorAnimation { duration: 600; easing.type: Easing.OutCubic } }
    Behavior on eqB { ColorAnimation { duration: 600; easing.type: Easing.OutCubic } }
    readonly property var eqColors: [eqA, eqB]
    function updateEqColors() {
        if (hasMedia && thumb.status === Image.Loading)
            return;
        eqTarget = coverPalette();
    }
    Connections {
        target: coverColors
        function onPaletteChanged() { Qt.callLater(win.updateEqColors); }
    }
    function coverPalette() {
        const fallback = Qt.color("white");
        if (!hasMedia || thumb.status !== Image.Ready || !coverColors.palette || coverColors.palette.length === 0)
            return [fallback, fallback];
        const lift = c => Qt.hsla(Math.max(0, c.hslHue), Math.min(1, c.hslSaturation * 1.15),
                                  Math.max(0.55, Math.min(0.72, c.hslLightness)), 1);
        const swatches = Array.from(coverColors.palette)
            .sort((x, y) => y.ratio - x.ratio)
            .map(p => Qt.color(p.color));
        const vivid = swatches.filter(c => c.hslSaturation > 0.25 && c.hslLightness > 0.12 && c.hslLightness < 0.92);
        if (!vivid.length)
            return [fallback, fallback];
        const pool = vivid;
        const first = pool[0];
        const hueGap = c => { const d = Math.abs(c.hslHue - first.hslHue); return Math.min(d, 1 - d); };
        const second = pool.find(c => hueGap(c) > 0.06) || pool[1] || first;
        return [lift(first), lift(second)];
    }
    // resync against the player now and then while it's visible
    Timer {
        interval: 5000; running: win.expanded && !!win.player; repeat: true; triggeredOnStart: true
        onTriggered: win.player.updatePosition()
    }

    function fmtTime(us) {
        const s = Math.max(0, Math.floor(us / 1000000));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    onHoveredChanged: {
        if (hovered) {
            collapseTimer.stop();
            expanded = true;
        } else {
            collapseTimer.restart();
        }
    }
    Timer {
        id: collapseTimer; interval: 300
        onTriggered: { win.expanded = false; win.revealed = false; }
    }

    // thin strip on the top edge, the only part that takes input while tucked away
    Item {
        id: trigger
        x: Math.round((win.width - win.notchWidth) / 2)
        y: 0
        width: win.notchWidth
        height: 3
        enabled: win.tucked
        HoverHandler { id: triggerHover }
    }
    // 0..1 while the pointer is held on the edge; drives the glow and reveals the island at 1
    property real holdProgress: 0
    readonly property bool holding: hiddenUp && triggerHover.hovered
    onHoldingChanged: {
        holdAnim.stop();
        holdAnim.to = holding ? 1 : 0;
        holdAnim.duration = holding ? holdDelay * (1 - holdProgress) : 380;
        holdAnim.easing.type = holding ? Easing.InOutSine : Easing.OutCubic;
        holdAnim.start();
    }
    NumberAnimation {
        id: holdAnim
        target: win; property: "holdProgress"
        onFinished: if (win.holding && win.holdProgress >= 1) { win.revealed = true; win.expanded = true; }
    }

    // edge glow, like the one a hidden panel shows; grows while held, fades as the island drops
    Shape {
        id: glow
        readonly property real glowWidth: win.notchWidth * (1.1 + 0.7 * win.holdProgress)
        readonly property real glowHeight: 18 + 34 * win.holdProgress
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: glowWidth
        height: glowWidth / 2
        opacity: Math.min(1, win.holdProgress * 1.6)
        visible: opacity > 0
        // the gradient is circular, so squash it into a flat ellipse hanging off the top edge
        transform: Scale { yScale: glow.glowHeight / (glow.glowWidth / 2) }
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: glow.width / 2; centerY: 0
                focalX: glow.width / 2; focalY: 0
                centerRadius: glow.width / 2
                GradientStop { position: 0; color: Qt.rgba(0.90, 0.95, 1, 0.95) }
                GradientStop { position: 0.35; color: Qt.rgba(0.62, 0.80, 1, 0.55) }
                GradientStop { position: 1; color: Qt.rgba(0.45, 0.65, 1, 0) }
            }
            startX: 0; startY: 0
            PathLine { x: glow.width; y: 0 }
            PathLine { x: glow.width; y: glow.height }
            PathLine { x: 0; y: glow.height }
            PathLine { x: 0; y: 0 }
        }
    }

    // slides the island up past the top edge while tucked; the springy expand is the drop's bounce
    // (overshooting the slide itself would open a gap between the island and the top edge)
    property real slide: hiddenUp ? 1 : 0
    Behavior on slide { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

    Item {
        id: island
        y: -win.slide * (height + 2)
        anchors.horizontalCenter: parent.horizontalCenter
        width: win.bodyWidth + win.shoulder * 2
        height: win.bodyHeight
        property real shoulder: win.shoulder
        property real radius: win.cornerRadius

        onXChanged: win.updateInputMask()
        onWidthChanged: win.updateInputMask()
        onHeightChanged: win.updateInputMask()

        ParallelAnimation {
            id: islandAnim
            property int easingType: Easing.OutBack
            NumberAnimation { target: island; property: "width"; to: win.bodyWidth + win.shoulder * 2; duration: win.animDuration; easing.type: islandAnim.easingType; easing.overshoot: 0.9 }
            NumberAnimation { target: island; property: "height"; to: win.bodyHeight; duration: win.animDuration; easing.type: islandAnim.easingType; easing.overshoot: 0.9 }
            NumberAnimation { target: island; property: "shoulder"; to: win.shoulder; duration: win.animDuration; easing.type: Easing.OutCubic }
            NumberAnimation { target: island; property: "radius"; to: win.cornerRadius; duration: win.animDuration; easing.type: Easing.OutCubic }
        }
        // the bindings above only seed the first frame; after that islandAnim owns these
        Component.onCompleted: { width = width; height = height; shoulder = shoulder; radius = radius; }

        // the trigger counts too, so a pointer resting on the edge keeps a freshly revealed island open
        HoverHandler {
            id: islandHover
        }

        // one closed outline, so there are no seams between body and flares
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                id: outline
                readonly property real w: island.width
                readonly property real h: island.height
                readonly property real f: island.shoulder
                readonly property real r: Math.max(0, Math.min(island.radius, h - f, (w - 2 * f) / 2))

                fillColor: "black"
                strokeWidth: -1
                startX: 0; startY: 0
                PathArc { x: outline.f; y: outline.f; radiusX: outline.f; radiusY: outline.f; direction: PathArc.Clockwise }
                PathLine { x: outline.f; y: outline.h - outline.r }
                PathArc { x: outline.f + outline.r; y: outline.h; radiusX: outline.r; radiusY: outline.r; direction: PathArc.Counterclockwise }
                PathLine { x: outline.w - outline.f - outline.r; y: outline.h }
                PathArc { x: outline.w - outline.f; y: outline.h - outline.r; radiusX: outline.r; radiusY: outline.r; direction: PathArc.Counterclockwise }
                PathLine { x: outline.w - outline.f; y: outline.f }
                PathArc { x: outline.w; y: 0; radiusX: outline.f; radiusY: outline.f; direction: PathArc.Clockwise }
                PathLine { x: 0; y: 0 }
            }
        }

        // ── live activity: album art on the left wing, equaliser on the right ──
        Item {
            anchors { fill: parent; leftMargin: island.shoulder; rightMargin: island.shoulder }
            id: activity
            clip: true
            opacity: 0
            visible: opacity > 0

            // laid out at the final size and centred, so it is revealed rather than squashed
            Item {
                anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
                width: win.notchWidth + win.activityWing * 2
                height: win.barHeight

                Rectangle {
                    x: 10; anchors.verticalCenter: parent.verticalCenter
                    width: win.barHeight - 10; height: width
                    radius: 5
                    color: "#1c1c1e"
                    clip: true
                    Image {
                        id: thumb
                        anchors.fill: parent
                        source: win.player ? win.player.artUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(64, 64)
                        onStatusChanged: if (status === Image.Ready) coverColors.update(); else if (status === Image.Error) Qt.callLater(win.updateEqColors)
                    }
                    Kirigami.Icon {
                        anchors.fill: parent; anchors.margins: 3
                        visible: thumb.status !== Image.Ready
                        source: "media-album-cover"; color: "#8e8e93"; isMask: true
                    }
                }
                // track name in the middle of the notch; a new track slides in from the right,
                // going back to the previous one slides it in from the left
                Item {
                    id: ticker
                    anchors.centerIn: parent
                    width: win.notchWidth - 16
                    height: parent.height
                    clip: true

                    readonly property string current: win.hasMedia ? win.player.track : ""
                    property string shown: ""
                    // titles we moved forward from, so a return to one of them reads as "previous"
                    property var history: []
                    onCurrentChanged: Qt.callLater(swap)
                    Component.onCompleted: swap()

                    function swap() {
                        const t = current;
                        if (t === shown) return;
                        slideAnim.stop();
                        if (shown === "" || t === "") {
                            incoming.text = t; incoming.x = 0; incoming.opacity = 1;
                            outgoing.text = "";
                            shown = t;
                            win.trackSwapped(0);
                            return;
                        }
                        const back = history.length > 0 && history[history.length - 1] === t;
                        if (back) history.pop();
                        else { history.push(shown); if (history.length > 50) history.shift(); }
                        const dir = back ? -1 : 1;
                        outgoing.text = shown;
                        incoming.text = t;
                        inX.from = dir * width; inX.to = 0;
                        outX.from = 0; outX.to = -dir * width;
                        shown = t;
                        slideAnim.start();
                        win.trackSwapped(dir);
                    }

                    ParallelAnimation {
                        id: slideAnim
                        NumberAnimation { id: inX; target: incoming; property: "x"; duration: 380; easing.type: Easing.OutCubic }
                        NumberAnimation { target: incoming; property: "opacity"; from: 0; to: 1; duration: 300; easing.type: Easing.OutCubic }
                        NumberAnimation { id: outX; target: outgoing; property: "x"; duration: 380; easing.type: Easing.OutCubic }
                        NumberAnimation { target: outgoing; property: "opacity"; from: 1; to: 0; duration: 240; easing.type: Easing.OutCubic }
                    }

                    component TickerText: Text {
                        width: ticker.width
                        anchors.verticalCenter: parent.verticalCenter
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        color: "white"
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    TickerText { id: outgoing; opacity: 0 }
                    TickerText { id: incoming }
                }
                Equalizer {
                    anchors.right: parent.right; anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: win.barHeight * 0.45
                    active: win.playing
                    colorA: win.eqColors[0]
                    colorB: win.eqColors[1]
                }
            }
        }

        // ── expanded content ──
        // clipped to the body so nothing spills out while the island grows or shrinks
        Item {
            anchors { fill: parent; leftMargin: island.shoulder; rightMargin: island.shoulder }
            clip: true

            Item {
                id: content
                // laid out at the final size, so it is revealed rather than reflowed every frame
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.barHeight
                width: win.expandedWidth - 44
                height: win.expandedHeight - win.barHeight - 18
                transformOrigin: Item.Top
                opacity: 0
                scale: 0.94
                visible: opacity > 0

                // album art
                Rectangle {
                    id: art
                    anchors { left: parent.left; top: parent.top }
                    height: parent.height - win.volumeRowHeight; width: height
                    radius: 14
                    color: "#1c1c1e"
                    clip: true
                    // two covers stacked: the old one stays until the new one has loaded, then the new
                    // one fades and settles in over it
                    Item {
                        id: artFader
                        anchors.fill: parent
                        readonly property string url: win.player ? win.player.artUrl : ""
                        property Image front: null
                        onUrlChanged: load()
                        Component.onCompleted: load()

                        function load() {
                            const back = front === artA ? artB : artA;
                            if (url === "") {
                                if (front) { artIn.target = null; artOut.target = front; front = null; artSwap.restart(); }
                                return;
                            }
                            back.source = url;
                            if (back.status === Image.Ready) show(back);
                        }
                        function show(img) {
                            if (img === front || img.source != url) return;
                            artSwap.stop();
                            const old = front;
                            img.z = 1;
                            if (old) old.z = 0;
                            img.opacity = 0;
                            artIn.target = img;
                            artOut.target = old;
                            front = img;
                            artSwap.start();
                        }

                        component Cover: Image {
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectCrop
                            sourceSize: Qt.size(256, 256)
                            asynchronous: true
                            opacity: 0
                            onStatusChanged: if (status === Image.Ready) artFader.show(this)
                        }
                        Cover { id: artA }
                        Cover { id: artB }

                        ParallelAnimation {
                            id: artSwap
                            NumberAnimation { id: artIn; property: "opacity"; to: 1; duration: 320; easing.type: Easing.OutCubic }
                            NumberAnimation { target: artIn.target; property: "scale"; from: 1.06; to: 1; duration: 420; easing.type: Easing.OutCubic }
                            // the old cover fades a little later, so the frame never shows through
                            SequentialAnimation {
                                PauseAnimation { duration: 200 }
                                NumberAnimation { id: artOut; property: "opacity"; to: 0; duration: 160 }
                            }
                        }
                    }
                    Kirigami.Icon {
                        anchors.centerIn: parent
                        width: parent.width * 0.45; height: width
                        source: "media-album-cover"
                        color: "#8e8e93"; isMask: true
                        opacity: artFader.front ? 0 : 1
                        Behavior on opacity { NumberAnimation { duration: 200 } }
                    }
                    // thin rim so dark covers don't melt into the black island
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: "transparent"
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.08)
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: if (win.player && win.player.canRaise) win.player.Raise()
                    }
                }

                Item {
                    id: info
                    anchors { left: art.right; leftMargin: 18; right: parent.right; top: parent.top; bottom: art.bottom }

                    // title and artist, with the cover-coloured visualiser beside them
                    Item {
                        id: header
                        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 2 }
                        height: titles.height

                        // a new track slides the titles out and the new ones in, the same way as the ticker
                        Column {
                            id: titles
                            anchors { left: parent.left; right: bigEq.left; rightMargin: 12 }
                            spacing: 2
                            transform: Translate { id: titlesShift }

                            readonly property string liveTitle: win.hasMedia ? win.player.track : "Nothing playing"
                            readonly property string liveArtist: win.hasMedia ? (win.player.artist || win.player.identity) : "Play something to see it here"
                            property string shownTitle: liveTitle
                            property string shownArtist: liveArtist
                            property int dir: 1
                            Component.onCompleted: { shownTitle = liveTitle; shownArtist = liveArtist; }
                            // the artist can arrive a moment after the title; follow it while not mid-swap
                            onLiveArtistChanged: if (!titleSwap.running) shownArtist = liveArtist

                            Connections {
                                target: win
                                function onTrackSwapped(dir) {
                                    titleSwap.stop();
                                    if (dir === 0) {
                                        titles.opacity = 1; titlesShift.x = 0;
                                        titles.shownTitle = titles.liveTitle; titles.shownArtist = titles.liveArtist;
                                        return;
                                    }
                                    titles.dir = dir;
                                    titleSwap.start();
                                }
                            }
                            SequentialAnimation {
                                id: titleSwap
                                ParallelAnimation {
                                    NumberAnimation { target: titles; property: "opacity"; to: 0; duration: 130; easing.type: Easing.InCubic }
                                    NumberAnimation { target: titlesShift; property: "x"; to: -titles.dir * 18; duration: 130; easing.type: Easing.InCubic }
                                }
                                ScriptAction { script: { titles.shownTitle = titles.liveTitle; titles.shownArtist = titles.liveArtist; titlesShift.x = titles.dir * 24; } }
                                ParallelAnimation {
                                    NumberAnimation { target: titles; property: "opacity"; to: 1; duration: 260; easing.type: Easing.OutCubic }
                                    NumberAnimation { target: titlesShift; property: "x"; to: 0; duration: 340; easing.type: Easing.OutCubic }
                                }
                            }

                            Text {
                                width: parent.width
                                text: titles.shownTitle
                                color: "white"
                                font.pixelSize: 16; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: titles.shownArtist
                                color: "#8e8e93"
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                        Equalizer {
                            id: bigEq
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            height: 18
                            visible: win.hasMedia
                            active: win.playing
                            colorA: win.eqColors[0]
                            colorB: win.eqColors[1]
                        }
                    }

                    // progress: a cover-coloured bar that thickens under the pointer
                    Item {
                        id: progress
                        anchors { left: parent.left; right: parent.right; top: header.bottom; topMargin: 12 }
                        height: 26
                        // faded rather than hidden, so a track that reports its length late doesn't blink
                        opacity: win.hasMedia && win.player.length > 0 ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 200 } }

                        Rectangle {
                            id: track
                            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 4 }
                            height: seek.containsMouse ? 7 : 5
                            Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                            radius: height / 2
                            color: Qt.rgba(1, 1, 1, 0.14)
                            Rectangle {
                                height: parent.height; radius: parent.radius
                                width: win.player && win.player.length > 0 ? Math.max(height, parent.width * Math.min(1, win.position / win.player.length)) : 0
                                Behavior on width { enabled: progressGlide.running; NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: win.eqColors[0] }
                                    GradientStop { position: 1; color: win.eqColors[1] }
                                }
                            }
                            MouseArea {
                                id: seek
                                anchors.fill: parent; anchors.margins: -6
                                hoverEnabled: true
                                enabled: !!win.player && win.player.canSeek
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    progressGlide.restart();
                                    win.player.position = win.player.length * Math.max(0, Math.min(1, (mouse.x - 6) / track.width));
                                    win.player.updatePosition();
                                }
                            }
                        }
                        Text { anchors { left: parent.left; bottom: parent.bottom } text: win.fmtTime(win.position); color: "#8e8e93"; font.pixelSize: 10; font.features: { "tnum": 1 } }
                        Text { anchors { right: parent.right; bottom: parent.bottom } text: win.player ? "-" + win.fmtTime(Math.max(0, win.player.length - win.position)) : ""; color: "#8e8e93"; font.pixelSize: 10; font.features: { "tnum": 1 } }
                    }

                    // controls
                    Row {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                        spacing: 26
                        opacity: win.hasMedia ? 1 : 0.35
                        IslandButton { anchors.verticalCenter: parent.verticalCenter; icon: "media-skip-backward"; enabled: win.hasMedia && win.player.canGoPrevious; onClicked: win.player.Previous() }
                        // play / pause: solid white disc
                        Item {
                            id: playButton
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40; height: 40
                            enabled: win.hasMedia && win.player.canControl
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: "white"
                                scale: playMouse.pressed ? 0.9 : playMouse.containsMouse ? 1.06 : 1
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                Kirigami.Icon {
                                    anchors.centerIn: parent
                                    // the play triangle looks off-centre without a nudge to the right
                                    anchors.horizontalCenterOffset: win.playing ? 0 : 1
                                    width: 20; height: 20
                                    source: win.playing ? "media-playback-pause" : "media-playback-start"
                                    isMask: true
                                    color: "black"
                                }
                            }
                            MouseArea {
                                id: playMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.player.PlayPause()
                            }
                        }
                        IslandButton { anchors.verticalCenter: parent.verticalCenter; icon: "media-skip-forward"; enabled: win.hasMedia && win.player.canGoNext; onClicked: win.player.Next() }
                    }
                }

                // the player's mixer volume across the full width: a row of ticks, lit in the cover
                // colours up to the level; click or drag anywhere on it, or scroll over it
                Item {
                    id: volumeRow
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                    height: win.volumeRowHeight - 12
                    readonly property bool usable: win.hasMedia && (win.mediaStreams.length > 0 || win.streamLevels[win.playerKey] !== undefined || win.player.canControl)
                    opacity: usable ? 1 : 0.35
                    enabled: usable

                    property bool dragging: false
                    property real dragLevel: 0
                    // the new level is reported back with a delay, so trust our own value for a moment
                    readonly property real level: dragging || settleTimer.running ? dragLevel : win.mediaVolume
                    // level to come back to when unmuting from the speaker icon
                    property real unmuteLevel: 0.5

                    function setLevel(v) {
                        v = Math.max(0, Math.min(1, Math.round(v * 100) / 100));
                        dragLevel = v;
                        settleTimer.restart();
                        win.setMediaVolume(v);
                    }
                    Timer { id: settleTimer; interval: 700 }

                    Kirigami.Icon {
                        id: speaker
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        width: 18; height: 18
                        source: volumeRow.level <= 0 ? "audio-volume-muted"
                              : volumeRow.level < 0.34 ? "audio-volume-low"
                              : volumeRow.level < 0.67 ? "audio-volume-medium" : "audio-volume-high"
                        isMask: true
                        color: speakerMouse.containsMouse ? "white" : "#8e8e93"
                        MouseArea {
                            id: speakerMouse
                            anchors.fill: parent; anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (win.mediaStreams.length > 0) {
                                    const mute = !win.mediaStreams[0].muted && volumeRow.level > 0;
                                    for (const st of win.mediaStreams) st.muted = mute;
                                    if (!mute && win.mediaStreams[0].volume === 0) volumeRow.setLevel(volumeRow.unmuteLevel);
                                } else if (volumeRow.level > 0) {
                                    volumeRow.unmuteLevel = volumeRow.level;
                                    volumeRow.setLevel(0);
                                } else {
                                    volumeRow.setLevel(volumeRow.unmuteLevel);
                                }
                            }
                        }
                    }
                    Text {
                        id: volumeText
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: 30
                        horizontalAlignment: Text.AlignRight
                        text: Math.round(volumeRow.level * 100)
                        color: "#8e8e93"
                        font.pixelSize: 11; font.features: { "tnum": 1 }
                    }

                    Item {
                        id: ticks
                        anchors { left: speaker.right; leftMargin: 12; right: volumeText.left; rightMargin: 10; top: parent.top; bottom: parent.bottom }
                        readonly property real tickWidth: 3
                        readonly property real gap: 3
                        readonly property int count: Math.max(1, Math.floor((width + gap) / (tickWidth + gap)))
                        readonly property bool active: volumeMouse.containsMouse || volumeRow.dragging

                        Row {
                            anchors.centerIn: parent
                            spacing: ticks.gap
                            Repeater {
                                model: ticks.count
                                Rectangle {
                                    required property int index
                                    readonly property real t: index / Math.max(1, ticks.count - 1)
                                    readonly property bool lit: (index + 0.5) / ticks.count <= volumeRow.level
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: ticks.tickWidth; radius: width / 2
                                    height: ticks.active ? ticks.height : ticks.height * 0.7
                                    Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                                    color: lit ? Qt.rgba(win.eqColors[0].r + (win.eqColors[1].r - win.eqColors[0].r) * t,
                                                         win.eqColors[0].g + (win.eqColors[1].g - win.eqColors[0].g) * t,
                                                         win.eqColors[0].b + (win.eqColors[1].b - win.eqColors[0].b) * t, 1)
                                               : Qt.rgba(1, 1, 1, 0.14)
                                }
                            }
                        }
                        MouseArea {
                            id: volumeMouse
                            anchors.fill: parent; anchors.margins: -6
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            function levelAt(x) { return (x - 6) / ticks.width; }
                            onPressed: mouse => { volumeRow.dragging = true; volumeRow.setLevel(levelAt(mouse.x)); }
                            onPositionChanged: mouse => { if (pressed) volumeRow.setLevel(levelAt(mouse.x)); }
                            onReleased: volumeRow.dragging = false
                            onCanceled: volumeRow.dragging = false
                            onWheel: wheel => volumeRow.setLevel(volumeRow.level + (wheel.angleDelta.y / 120) * 0.05)
                        }
                    }
                }
            }
        }
    }
}
