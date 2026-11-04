import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.private.volume as PlasmaPa
import org.kde.plasma.private.mpris as Mpris

// Icons-only dock: pinned apps and running windows grouped per app, with a small
// name label on hover instead of Plasma's large tooltip cards.
PlasmoidItem {
    id: root

    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.constraintHints: Plasmoid.CanFillArea
    preferredRepresentation: fullRepresentation

    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical
    readonly property real thickness: vertical ? width : height
    readonly property int iconSize: Math.max(16, Math.min(24, thickness - 8))
    readonly property int spacing: 18

    TaskManager.VirtualDesktopInfo { id: desktopInfo }
    TaskManager.ActivityInfo { id: activityInfo }

    // set up like the stock icons-only task manager with its default settings
    TaskManager.TasksModel {
        id: tasksModel
        virtualDesktop: desktopInfo.currentDesktop
        activity: activityInfo.currentActivity
        // all desktops, like the stock default: a game the stage manager parks on its own desktop stays reachable
        filterByVirtualDesktop: false
        filterByActivity: true
        hideActivatedLaunchers: true
        sortMode: TaskManager.TasksModel.SortManual
        launchInPlace: true
        separateLaunchers: false
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false

        onLauncherListChanged: {
            if (String(launcherList) !== String(Plasmoid.configuration.launchers))
                Plasmoid.configuration.launchers = launcherList;
        }
        Component.onCompleted: launcherList = Plasmoid.configuration.launchers
    }
    // pins added from outside (e.g. dropping an app on the dock spacer)
    Connections {
        target: Plasmoid.configuration
        function onLaunchersChanged() {
            if (String(tasksModel.launcherList) !== String(Plasmoid.configuration.launchers))
                tasksModel.launcherList = Plasmoid.configuration.launchers;
        }
    }

    // stock click behaviour: launch, activate, minimise when already active,
    // and cycle through an app's windows when it has several
    function activate(task) {
        const m = task.model;
        if (m.IsLauncher) {
            tasksModel.requestNewInstance(task.modelIndex);
        } else if (m.IsGroupParent) {
            const children = [];
            for (let i = 0; i < tasksModel.rowCount(task.modelIndex); i++)
                children.push(tasksModel.makeModelIndex(task.index, i));
            const active = children.findIndex(c => tasksModel.data(c, TaskManager.AbstractTasksModel.IsActive));
            if (active >= 0) {
                tasksModel.requestActivate(children[(active + 1) % children.length]);
            } else {
                let best = children[0], bestTime = -1;
                for (const c of children) {
                    const t = tasksModel.data(c, TaskManager.AbstractTasksModel.LastActivated);
                    if (t && t.getTime() > bestTime) { best = c; bestTime = t.getTime(); }
                }
                tasksModel.requestActivate(best);
            }
        } else if (m.IsActive) {
            tasksModel.requestToggleMinimized(task.modelIndex);
        } else if (!m.IsStartup) {
            tasksModel.requestActivate(task.modelIndex);
        }
    }

    // Force Quit: SIGKILL every process behind the task (each window's, for a grouped app)
    P5Support.DataSource {
        id: executable
        engine: "executable"
        onNewData: source => disconnectSource(source)
    }
    function forceQuit(task) {
        const pids = new Set();
        const add = idx => {
            const pid = tasksModel.data(idx, TaskManager.AbstractTasksModel.AppPid);
            if (pid > 0) pids.add(pid);
        };
        add(task.modelIndex);
        for (let i = 0; i < tasksModel.rowCount(task.modelIndex); i++)
            add(tasksModel.makeModelIndex(task.index, i));
        if (pids.size)
            executable.connectSource("kill -9 " + Array.from(pids).join(" "));
    }

    // ── hover label ──
    // the app name in a small pill; apps playing sound also get mute, a volume slider and a
    // percentage, and the label then stays open while the pointer is on it
    property Item hoveredTask: null
    property Item labelTask: null
    readonly property bool labelHovered: labelHover.hovered
    Timer { id: showTimer; interval: 350; onTriggered: root.labelTask = root.hoveredTask }
    Timer {
        id: hideTimer
        interval: root.labelTask && (root.labelTask.hasAudio || root.labelTask.player) ? 300 : 120
        onTriggered: if (!root.hoveredTask && !root.labelHovered) root.labelTask = null
    }
    onLabelHoveredChanged: if (!labelHovered && !hoveredTask) hideTimer.restart()
    function hoverChanged(task, hovered) {
        if (hovered) {
            hoveredTask = task;
            hideTimer.stop();
            // moving along the dock while a label is up switches it straight away
            if (labelTask) labelTask = task;
            else showTimer.restart();
        } else if (hoveredTask === task) {
            hoveredTask = null;
            showTimer.stop();
            hideTimer.restart();
        }
    }

    // media players (MPRIS), matched to dock apps the way the stock task manager does
    property int mprisRevision: 0
    Mpris.Mpris2Model { id: mpris }
    Instantiator {
        id: players
        model: mpris
        delegate: QtObject {
            required property var container
            required property string desktopEntry
            required property string identity
            required property bool isMultiplexer
        }
        onObjectAdded: root.mprisRevision++
        onObjectRemoved: root.mprisRevision++
    }
    // the stock lookup goes by desktop entry or process id; Flatpak apps miss on both
    // (Tidal says "tidal-hifi" for com.mastermindzh.tidal-hifi.desktop, and its D-Bus pid is
    // the sandbox proxy's), so fall back to matching the desktop entry as a suffix, then the name
    function playerFor(launcherUrl, pid, appName) {
        const direct = mpris.playerForLauncherUrl(launcherUrl, pid);
        if (direct) return direct;
        const base = String(launcherUrl).replace(/^applications:/, "").replace(/^.*\//, "").replace(/\.desktop$/, "").toLowerCase();
        const name = (appName || "").toLowerCase();
        let byName = null;
        for (let i = 0; i < players.count; i++) {
            const p = players.objectAt(i);
            if (!p || p.isMultiplexer) continue;
            const de = (p.desktopEntry || "").toLowerCase();
            if (de && base && (base === de || base.endsWith("." + de) || de.endsWith("." + base)))
                return p.container;
            if (!byName && name && p.identity.toLowerCase() === name)
                byName = p.container;
        }
        return byName;
    }

    PlasmaCore.Dialog {
        id: label
        readonly property Item task: root.labelTask
        readonly property bool audio: !!task && task.hasAudio
        readonly property var player: task ? task.player : null
        readonly property bool media: !!player && player.canControl
        readonly property bool interactive: audio || media
        type: PlasmaCore.Dialog.Tooltip
        location: Plasmoid.location
        backgroundHints: PlasmaCore.Dialog.NoBackground
        outputOnly: !interactive
        visualParent: task
        visible: !!task && labelText.text !== ""

        mainItem: Item {
            width: pill.width
            // the clear strip under the pill bridges the gap to the dock, so the pointer
            // can travel up to the controls without the label closing
            height: pill.height + 6
            HoverHandler { id: labelHover }

            Rectangle {
                id: pill
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                width: label.interactive ? body.width + 20 : labelText.implicitWidth + 16
                height: label.interactive ? body.height + 14 : labelText.implicitHeight + 6
                radius: label.interactive ? 10 : 6
                color: Qt.rgba(0.11, 0.11, 0.12, 0.94)
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.12)

                Column {
                    id: body
                    anchors.centerIn: parent
                    spacing: 7

                    Text {
                        id: labelText
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: label.task ? (label.task.model.AppName || label.task.model.display || "") : ""
                        color: label.media ? "#8e8e93" : "white"
                        font.pixelSize: label.media ? 11 : 12
                    }

                    // now playing: cover, track and artist
                    Row {
                        visible: label.media
                        spacing: 9
                        Rectangle {
                            width: 36; height: 36; radius: 6
                            color: "#2c2c2e"
                            clip: true
                            Image {
                                id: labelArt
                                anchors.fill: parent
                                source: label.player ? label.player.artUrl : ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize: Qt.size(72, 72)
                            }
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: 18; height: 18
                                visible: labelArt.status !== Image.Ready
                                source: "media-album-cover"
                                isMask: true
                                color: "#8e8e93"
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 150
                            spacing: 1
                            Text {
                                width: parent.width
                                text: label.player ? (label.player.track || "Nothing playing") : ""
                                color: "white"
                                font.pixelSize: 12; font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                visible: text !== ""
                                text: label.player ? label.player.artist : ""
                                color: "#8e8e93"
                                font.pixelSize: 11
                                elide: Text.ElideRight
                            }
                        }
                    }

                    // previous / play-pause / next
                    Row {
                        visible: label.media
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 18
                        component MediaButton: Item {
                            id: mb
                            property string icon
                            property real size: 16
                            signal clicked()
                            width: size + 10; height: size + 10
                            opacity: enabled ? 1 : 0.35
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: "white"
                                opacity: mbMouse.pressed ? 0.22 : mbMouse.containsMouse ? 0.12 : 0
                            }
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: mb.size; height: mb.size
                                source: mb.icon
                                isMask: true
                                color: "white"
                            }
                            MouseArea {
                                id: mbMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mb.clicked()
                            }
                        }
                        MediaButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "media-skip-backward"
                            enabled: !!label.player && label.player.canGoPrevious
                            onClicked: label.player.Previous()
                        }
                        MediaButton {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 20
                            icon: label.player && label.player.playbackStatus === Mpris.PlaybackStatus.Playing ? "media-playback-pause" : "media-playback-start"
                            enabled: !!label.player && (label.player.canPlay || label.player.canPause)
                            onClicked: label.player.PlayPause()
                        }
                        MediaButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "media-skip-forward"
                            enabled: !!label.player && label.player.canGoNext
                            onClicked: label.player.Next()
                        }
                    }

                    // mute, volume slider, percentage
                    Row {
                        id: volumeRow
                        visible: label.audio
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        height: 18

                        Kirigami.Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14
                            source: !label.task ? "" : label.task.muted || label.task.loudestVolume === 0 ? "audio-volume-muted"
                                  : label.task.loudestVolume < root.normalVolume / 3 ? "audio-volume-low"
                                  : label.task.loudestVolume < root.normalVolume * 2 / 3 ? "audio-volume-medium" : "audio-volume-high"
                            isMask: true
                            color: "white"
                            opacity: muteMouse.containsMouse ? 1 : 0.8
                            MouseArea {
                                id: muteMouse
                                anchors.fill: parent
                                anchors.margins: -4
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleMuted(label.task)
                            }
                        }

                        Item {
                            id: slider
                            anchors.verticalCenter: parent.verticalCenter
                            width: 120; height: 18
                            readonly property real value: label.task ? Math.min(1, label.task.loudestVolume / root.normalVolume) : 0
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width; height: 4; radius: 2
                                color: Qt.rgba(1, 1, 1, 0.18)
                                Rectangle {
                                    width: Math.max(height, parent.width * slider.value)
                                    height: parent.height; radius: 2
                                    color: "white"
                                    opacity: label.task && label.task.muted ? 0.4 : 1
                                }
                            }
                            Rectangle {
                                width: 12; height: 12; radius: 6
                                anchors.verticalCenter: parent.verticalCenter
                                x: (parent.width - width) * slider.value
                                color: "white"
                                scale: sliderMouse.pressed ? 1.15 : 1
                                Behavior on scale { NumberAnimation { duration: 100 } }
                            }
                            MouseArea {
                                id: sliderMouse
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                function set(m) {
                                    const v = Math.max(0, Math.min(1, (m.x - 4) / slider.width));
                                    root.setVolume(label.task, Math.round(v * root.normalVolume));
                                }
                                onPressed: m => set(m)
                                onPositionChanged: m => { if (pressed) set(m); }
                                onWheel: w => root.setVolume(label.task, Math.round(Math.max(0, Math.min(1, slider.value + (w.angleDelta.y > 0 ? 0.05 : -0.05))) * root.normalVolume))
                            }
                        }

                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 30
                            horizontalAlignment: Text.AlignRight
                            text: Math.round(slider.value * 100) + "%"
                            color: "#c7c7cc"
                            font.pixelSize: 11
                            font.features: { "tnum": 1 }
                        }
                    }
                }
            }
        }
    }

    // ── order ──
    // Pinned apps keep their pinned slot whether or not they're running (the model's own
    // launch-in-place didn't hold here); unpinned running apps follow, in the order they
    // were last dragged to. Items are placed by slot, so the order lives here, not in the model.
    readonly property int pitch: iconSize + spacing
    property var extraOrder: []  // launcher urls of unpinned apps, in the order they were dragged to
    property int dragRow: -1
    property int dragSlot: -1
    // bumped on every model change; slot bindings read the model directly, so a new window
    // lands in its slot on the first frame instead of flashing at the end first
    property int revision: 0

    function urlOf(row) {
        const url = tasksModel.data(tasksModel.makeModelIndex(row), TaskManager.AbstractTasksModel.LauncherUrlWithoutIcon);
        return url ? url.toString() : "";
    }
    function pinnedPos(row) {
        const url = urlOf(row);
        return url ? tasksModel.launcherPosition(url) : -1;
    }
    function baseOrder() {
        const keys = [];
        for (let i = 0; i < tasksModel.count; i++) {
            const p = pinnedPos(i);
            const e = p >= 0 ? -1 : extraOrder.indexOf(urlOf(i));
            keys.push(p >= 0 ? p : 10000 + (e >= 0 ? e : 5000 + i));
        }
        return keys.map((k, i) => i).sort((a, b) => keys[a] - keys[b] || a - b);
    }
    // the dragged item is lifted out and dropped in at the slot under the pointer
    function slotFor(row) {
        let o = baseOrder();
        if (dragRow >= 0 && dragSlot >= 0) {
            o = o.filter(r => r !== dragRow);
            o.splice(Math.min(dragSlot, o.length), 0, dragRow);
        }
        const slot = o.indexOf(row);
        return slot >= 0 ? slot : row;
    }
    function commitDrag() {
        const order = baseOrder();
        const o = order.filter(r => r !== dragRow);
        o.splice(Math.min(dragSlot, o.length), 0, dragRow);
        const pinnedCount = order.filter(r => pinnedPos(r) >= 0).length;
        const launchers = [], extra = [];
        o.forEach((r, i) => {
            const p = pinnedPos(r);
            const url = urlOf(r);
            // dropping an unpinned app among the pinned ones pins it, like the macOS dock
            if (p >= 0) launchers.push(tasksModel.launcherList[p]);
            else if (r === dragRow && i < pinnedCount && url) launchers.push(url);
            else if (url) extra.push(url);
        });
        extraOrder = extra;
        dragRow = -1;
        dragSlot = -1;
        if (String(launchers) !== String(tasksModel.launcherList))
            tasksModel.launcherList = launchers;
        revision++;
    }
    // Bumped after the model finishes changing, never while it's mid-change: writing properties
    // from inside a model or screen update re-lays out the panel at a bad moment (a plasmashell
    // crash in the panel's layout engine on a resolution switch). New items still land in place:
    // each slot binding reads the model itself and re-evaluates when its row index changes.
    function bump() { revision++; }
    Connections {
        target: tasksModel
        function onRowsInserted() { root.dragRow = -1; Qt.callLater(root.bump); }
        function onRowsRemoved() { root.dragRow = -1; Qt.callLater(root.bump); }
        function onRowsMoved() { Qt.callLater(root.bump); }
        function onModelReset() { Qt.callLater(root.bump); }
        function onDataChanged() { Qt.callLater(root.bump); }
        function onLauncherListChanged() { Qt.callLater(root.bump); }
    }

    // ── audio ──
    // the app's playback streams, matched like the stock task manager: Flatpak/portal app id,
    // then process id, then application name
    property int streamsRevision: 0
    Instantiator {
        id: streams
        model: PlasmaPa.PulseObjectFilterModel {
            filters: [ { role: "VirtualStream", value: false } ]
            sourceModel: PlasmaPa.SinkInputModel {}
        }
        delegate: QtObject {
            required property var model
            readonly property int pid: model.Client?.properties["application.process.id"] ?? 0
            readonly property string appName: model.Client?.properties["application.name"] ?? ""
            readonly property string portalAppId: model.Client?.properties["pipewire.access.portal.app_id"] ?? ""
            readonly property bool muted: model.Muted
            readonly property bool corked: model.Corked
            readonly property int volume: model.Volume
        }
        onObjectAdded: root.streamsRevision++
        onObjectRemoved: root.streamsRevision++
    }
    function streamsFor(appId, pid, appName) {
        const all = [];
        for (let i = 0; i < streams.count; i++) {
            const s = streams.objectAt(i);
            if (s) all.push(s);
        }
        const id = (appId || "").replace(/\.desktop$/, "");
        let found = id ? all.filter(s => s.portalAppId && s.portalAppId === id) : [];
        if (!found.length && pid > 0) found = all.filter(s => s.pid === pid && !s.portalAppId);
        if (!found.length && appName) {
            const name = appName.toLowerCase();
            found = all.filter(s => s.appName.toLowerCase() === name);
        }
        return found;
    }
    readonly property int normalVolume: PlasmaPa.PulseAudio.NormalVolume
    function setVolume(task, v) {
        const list = task.audioStreams;
        const loudest = list.reduce((m, s) => Math.max(m, s.volume), 0);
        list.forEach(s => {
            // keep the streams' relative levels, like the stock slider
            let nv = v;
            if (v > 0 && loudest > 0) nv = Math.min(Math.round(s.volume / loudest * v), normalVolume);
            s.model.Volume = nv;
            s.model.Muted = nv === 0;
        });
    }
    function toggleMuted(task) {
        const mute = !task.muted;
        task.audioStreams.forEach(s => s.model.Muted = mute);
    }

    fullRepresentation: Item {
        readonly property real stripLength: Math.max(0, tasksModel.count * root.pitch - root.spacing)
        Layout.fillHeight: !root.vertical
        Layout.fillWidth: root.vertical
        Layout.minimumWidth: root.vertical ? 0 : stripLength
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: root.vertical ? -1 : Layout.minimumWidth
        Layout.minimumHeight: root.vertical ? stripLength : 0
        Layout.preferredHeight: Layout.minimumHeight
        Layout.maximumHeight: root.vertical ? Layout.minimumHeight : -1

        Item {
            id: strip
            anchors.fill: parent

            Repeater {
                model: tasksModel

                delegate: Item {
                    id: task
                    required property int index
                    required property var model
                    readonly property var modelIndex: tasksModel.makeModelIndex(index)
                    readonly property bool running: !model.IsLauncher && !model.IsStartup
                    readonly property int slot: { root.revision; root.dragRow; root.dragSlot; tasksModel.count; return root.slotFor(index); }
                    readonly property var audioStreams: { root.streamsRevision; return running ? root.streamsFor(model.AppId, model.AppPid, model.AppName) : []; }
                    readonly property bool hasAudio: audioStreams.length > 0
                    readonly property bool playingAudio: audioStreams.some(s => !s.corked)
                    readonly property bool muted: hasAudio && audioStreams.every(s => s.muted)
                    readonly property int loudestVolume: audioStreams.reduce((m, s) => Math.max(m, s.volume), 0)
                    readonly property var player: { root.mprisRevision; return running ? root.playerFor(model.LauncherUrlWithoutIcon, model.AppPid, model.AppName) : null; }
                    readonly property bool dragging: root.dragRow === index
                    property real dragPos: 0
                    property bool ready: false

                    width: root.vertical ? root.thickness : root.iconSize
                    height: root.vertical ? root.iconSize : root.thickness
                    x: root.vertical ? 0 : (dragging ? dragPos : slot * root.pitch)
                    y: root.vertical ? (dragging ? dragPos : slot * root.pitch) : 0
                    z: dragging ? 1 : 0
                    Behavior on x { enabled: task.ready && !task.dragging; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
                    Behavior on y { enabled: task.ready && !task.dragging; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

                    // for the minimise / restore animation
                    function publishGeometry() {
                        const p = mapToGlobal(0, 0);
                        tasksModel.requestPublishDelegateGeometry(modelIndex, Qt.rect(p.x, p.y, width, height), task);
                    }
                    onSlotChanged: Qt.callLater(publishGeometry)
                    Component.onCompleted: { Qt.callLater(publishGeometry); ready = true; }

                    Kirigami.Icon {
                        id: icon
                        anchors.centerIn: parent
                        width: root.iconSize
                        height: root.iconSize
                        source: task.model.decoration
                        active: mouse.containsMouse
                        opacity: task.model.IsStartup ? 0.6 : 1
                        scale: task.dragging ? 1.15 : mouse.pressed ? 0.88 : 1
                        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    }

                    // running indicator
                    Rectangle {
                        visible: task.running && !task.dragging
                        width: 4; height: 4; radius: 2
                        x: root.vertical ? 1 : (parent.width - width) / 2
                        y: root.vertical ? (parent.height - height) / 2 : parent.height - height - 1
                        color: task.model.IsDemandingAttention ? "#D97757" : "white"
                        opacity: task.model.IsActive ? 0.95 : 0.5
                    }

                    // speaker on apps playing sound (or muted); click toggles mute
                    Rectangle {
                        id: speaker
                        visible: (task.playingAudio || task.muted) && !task.dragging
                        z: 2
                        width: 13; height: 13; radius: 6.5
                        x: icon.x + icon.width - width + 4
                        y: icon.y - 3
                        color: Qt.rgba(0.11, 0.11, 0.12, 0.95)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.15)
                        Kirigami.Icon {
                            anchors.centerIn: parent
                            width: 9; height: 9
                            source: task.muted ? "audio-volume-muted" : "audio-volume-high"
                            isMask: true
                            color: "white"
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -2
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.toggleMuted(task)
                        }
                    }

                    MouseArea {
                        id: mouse
                        anchors.fill: parent
                        // cover the gaps too, so the label doesn't flicker between icons
                        anchors.leftMargin: root.vertical ? 0 : -root.spacing / 2
                        anchors.rightMargin: root.vertical ? 0 : -root.spacing / 2
                        anchors.topMargin: root.vertical ? -root.spacing / 2 : 0
                        anchors.bottomMargin: root.vertical ? -root.spacing / 2 : 0
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton

                        property real pressAlong: 0
                        property real grabOffset: 0
                        property bool dragActive: false
                        property bool wasDragged: false
                        // pointer position along the dock, in strip coordinates
                        function along(m) { return root.vertical ? task.y + y + m.y : task.x + x + m.x; }

                        onContainsMouseChanged: root.hoverChanged(task, containsMouse)
                        onPressed: m => {
                            root.labelTask = null;
                            pressAlong = along(m);
                            dragActive = false;
                            wasDragged = false;
                        }
                        onPositionChanged: m => {
                            if (!(m.buttons & Qt.LeftButton)) return;
                            const a = along(m);
                            if (!dragActive && Math.abs(a - pressAlong) > 6) {
                                dragActive = true;
                                grabOffset = pressAlong - task.slot * root.pitch;
                                task.dragPos = task.slot * root.pitch;
                                root.dragSlot = task.slot;
                                root.dragRow = task.index;
                            }
                            if (dragActive) {
                                task.dragPos = Math.max(0, Math.min((tasksModel.count - 1) * root.pitch, a - grabOffset));
                                root.dragSlot = Math.round(task.dragPos / root.pitch);
                            }
                        }
                        onReleased: {
                            if (dragActive) {
                                dragActive = false;
                                wasDragged = true;
                                root.commitDrag();
                            }
                        }
                        onCanceled: { dragActive = false; root.dragRow = -1; root.dragSlot = -1; }
                        onClicked: m => {
                            if (wasDragged) { wasDragged = false; return; }
                            if (m.button === Qt.MiddleButton || (m.button === Qt.LeftButton && (m.modifiers & Qt.ShiftModifier)))
                                tasksModel.requestNewInstance(task.modelIndex);
                            else if (m.button === Qt.LeftButton)
                                root.activate(task);
                            else
                                menuComponent.createObject(task, { task: task }).openRelative();
                        }
                    }
                }
            }
        }
    }

    Component {
        id: menuComponent
        PlasmaExtras.Menu {
            id: menu
            property Item task
            visualParent: task
            placement: PlasmaExtras.Menu.TopPosedLeftAlignedPopup
            onStatusChanged: if (status === PlasmaExtras.Menu.Closed) destroy()

            PlasmaExtras.MenuItem {
                text: menu.task.model.IsLauncher ? "Open" : "New Window"
                icon: "window-new"
                onClicked: tasksModel.requestNewInstance(menu.task.modelIndex)
            }
            PlasmaExtras.MenuItem {
                text: menu.task.model.HasLauncher ? "Unpin from Dock" : "Pin to Dock"
                icon: menu.task.model.HasLauncher ? "window-unpin" : "window-pin"
                visible: !!menu.task.model.LauncherUrlWithoutIcon.toString()
                onClicked: {
                    const url = menu.task.model.LauncherUrlWithoutIcon;
                    if (menu.task.model.HasLauncher) tasksModel.requestRemoveLauncher(url);
                    else tasksModel.requestAddLauncher(url);
                }
            }
            PlasmaExtras.MenuItem {
                separator: true
                visible: !menu.task.model.IsLauncher
            }
            PlasmaExtras.MenuItem {
                text: menu.task.model.IsGroupParent ? "Close All" : "Close"
                icon: "window-close"
                visible: !menu.task.model.IsLauncher
                onClicked: tasksModel.requestClose(menu.task.modelIndex)
            }
            PlasmaExtras.MenuItem {
                text: "Force Quit"
                icon: "process-stop"
                visible: !menu.task.model.IsLauncher
                onClicked: root.forceQuit(menu.task)
            }
        }
    }
}
