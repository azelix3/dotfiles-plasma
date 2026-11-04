import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager
import org.kde.plasma.private.mpris as Mpris

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    // ---- state, refreshed by polling while the popup is open ----
    // hardware is detected on every poll, so a dongle plugged in (or a driver installed) shows up live
    property bool wifiDevice: false
    property bool wifiOn: false
    property string wifiName: ""
    property string ethState: ""
    property bool btDevice: false
    property bool btOn: false
    property string btConnected: ""
    property real volume: 0
    property bool muted: false
    property bool micMuted: false
    property real brightness: 0
    property int maxBrightness: 10000
    property bool nightLight: false
    property bool keepAwake: false
    property var sinks: []          // [{ name, desc }]
    property string defaultSink: ""
    property bool volumeDragging: false
    property bool brightnessDragging: false
    readonly property bool focusOn: notificationSettings.notificationsInhibitedUntil > new Date()

    readonly property string statusCmd: [
        "echo wifidev=$(nmcli -t -f TYPE dev | grep -cx wifi)",
        "echo wifi=$(nmcli -t -f WIFI radio)",
        "echo ssid=$(nmcli -t -f TYPE,STATE,CONNECTION dev | grep '^wifi:connected:' | head -1 | cut -d: -f3-)",
        "echo eth=$(nmcli -t -f TYPE,STATE,CONNECTION dev | grep '^ethernet:' | head -1 | cut -d: -f2-)",
        "echo btdev=$(ls /sys/class/bluetooth 2>/dev/null | grep -c '^hci')",
        // bluetoothctl hangs without an adapter, so only ask it when one exists
        "if ls /sys/class/bluetooth 2>/dev/null | grep -q '^hci'; then echo bt=$(timeout 2 bluetoothctl show 2>/dev/null | awk '/Powered:/{print $2; exit}'); echo btconn=$(timeout 2 bluetoothctl devices Connected 2>/dev/null | head -1 | cut -d' ' -f3-); fi",
        "echo vol=$(wpctl get-volume @DEFAULT_AUDIO_SINK@)",
        "echo mic=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@)",
        "echo night=$(qdbus6 org.kde.KWin /org/kde/KWin/NightLight org.kde.KWin.NightLight.running)",
        "echo awake=$(pgrep -f 'bin/cc-keep-awak[e]' >/dev/null && echo yes || echo no)",
        "echo default=$(pactl get-default-sink)",
        "pactl -f json list sinks | python3 -I -c 'import json,sys;[print(\"sink=\"+s[\"name\"]+\"\\t\"+s[\"description\"]) for s in json.load(sys.stdin)]'",
        "echo bri=$(qdbus6 org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display.Brightness)/$(qdbus6 org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display.MaxBrightness)",
        "true"
    ].join("; ")

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            if (source === root.statusCmd)
                root.parseStatus(data["stdout"] || "");
            disconnectSource(source);
        }
        function run(cmd) { connectSource(cmd); }
    }

    function parseStatus(out) {
        const found = [];
        let bt = "", btconn = "";
        for (const line of out.split("\n")) {
            const i = line.indexOf("=");
            if (i < 0)
                continue;
            const key = line.slice(0, i), val = line.slice(i + 1).trim();
            if (key === "wifidev") wifiDevice = parseInt(val) > 0;
            else if (key === "wifi") wifiOn = val === "enabled";
            else if (key === "ssid") wifiName = val;
            else if (key === "eth") ethState = val;
            else if (key === "btdev") btDevice = parseInt(val) > 0;
            else if (key === "bt") bt = val;
            else if (key === "btconn") btconn = val;
            else if (key === "vol") {
                const m = val.match(/([0-9.]+)/);
                if (m && !volumeDragging) volume = Math.min(1, parseFloat(m[1]));
                muted = val.indexOf("MUTED") >= 0;
            } else if (key === "mic") micMuted = val.indexOf("MUTED") >= 0;
            else if (key === "night") nightLight = val === "true";
            else if (key === "awake") keepAwake = val === "yes";
            else if (key === "default") defaultSink = val;
            else if (key === "sink") {
                const t = val.indexOf("\t");
                if (t > 0) found.push({ name: val.slice(0, t), desc: val.slice(t + 1) });
            } else if (key === "bri") {
                const parts = val.split("/");
                if (parts.length === 2 && parseInt(parts[1]) > 0 && !brightnessDragging) {
                    maxBrightness = parseInt(parts[1]);
                    brightness = parseInt(parts[0]) / maxBrightness;
                }
            }
        }
        btOn = btDevice && bt === "yes";
        btConnected = btDevice ? btconn : "";
        if (JSON.stringify(found) !== JSON.stringify(sinks)) sinks = found;
    }
    function refresh() { exec.run(statusCmd); }

    Timer {
        interval: 2000
        repeat: true
        running: root.expanded
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    // opens something outside the panel, closing the panel first
    function launch(cmd) {
        root.expanded = false;
        exec.run(cmd);
    }
    function openSettings(module) { launch("systemsettings " + module); }

    NotificationManager.Settings { id: notificationSettings }

    function toggleFocus() {
        if (focusOn) {
            notificationSettings.notificationsInhibitedUntil = undefined;
            notificationSettings.revokeApplicationInhibitions();
        } else {
            const d = new Date();
            d.setFullYear(d.getFullYear() + 1);   // "until turned off"
            notificationSettings.notificationsInhibitedUntil = d;
        }
        notificationSettings.save();
    }

    // Night Light as a plain on/off: constant warm colour while on. KWin only rereads the
    // setting when told about the change, hence --notify
    function toggleNightLight() {
        nightLight = !nightLight;
        exec.run("kwriteconfig6 --notify --file kwinrc --group NightColor --key Mode Constant; "
                 + "kwriteconfig6 --notify --file kwinrc --group NightColor --key Active " + nightLight);
    }

    // keeps the screen on and the PC awake for as long as the helper runs (it holds the
    // inhibitions on its own D-Bus connection); the [e] stops pgrep/pkill matching their own shell
    function toggleKeepAwake() {
        keepAwake = !keepAwake;
        exec.run(keepAwake
                 ? "setsid -f $HOME/.local/bin/cc-keep-awake >/dev/null 2>&1"
                 : "pkill -f 'bin/cc-keep-awak[e]'");
    }

    function sinkIsMonitor(s) { return /hdmi|displayport/i.test(s.name); }
    function sinkLabel(s) {
        if (sinkIsMonitor(s)) return "Monitor";
        return s.desc.replace(/\s*[(\[].*$/, "").trim() || s.desc;
    }
    function sinkIcon(s) {
        if (sinkIsMonitor(s)) return "video-display-symbolic";
        if (/headphone|usb/i.test(s.name + s.desc)) return "audio-headphones-symbolic";
        return "audio-speakers-symbolic";
    }

    Mpris.Mpris2Model { id: mpris2Model }
    readonly property var player: mpris2Model.currentPlayer
    readonly property bool hasMedia: !!player && player.track !== ""
    readonly property bool playing: !!player && player.playbackStatus === Mpris.PlaybackStatus.Playing
    // players only report position on seek/state changes; ask while the panel shows it
    Timer {
        interval: 1000
        repeat: true
        running: root.expanded && root.playing
        triggeredOnStart: true
        onTriggered: root.player.updatePosition()
    }
    function fmtTime(us) {
        const s = Math.max(0, Math.floor(us / 1000000));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    // ---- menu bar icon: two stacked toggle switches, like macOS ----
    compactRepresentation: Item {
        id: button
        Layout.fillHeight: true
        Layout.minimumWidth: Kirigami.Units.gridUnit * 1.9
        Layout.preferredWidth: Layout.minimumWidth

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: parent.height - 6
            radius: height / 2
            color: "white"
            opacity: root.expanded ? 0.28 : 0
        }

        Column {
            anchors.centerIn: parent
            spacing: Math.max(2, Math.round(button.height * 0.08))
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    width: Math.round(button.height * 0.55)
                    height: Math.round(button.height * 0.2)
                    radius: height / 2
                    color: "transparent"
                    border.width: Math.max(1, Math.round(height * 0.16))
                    border.color: "white"
                    Rectangle {
                        width: parent.height
                        height: parent.height
                        radius: height / 2
                        x: index === 0 ? 0 : parent.width - width
                        color: "white"
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.expanded = !root.expanded
        }
    }

    // ---- shared pieces ----
    readonly property color ink: Kirigami.Theme.textColor
    readonly property color accent: Kirigami.Theme.highlightColor

    component Tile: Rectangle {
        radius: Kirigami.Units.gridUnit * 0.9
        color: Qt.alpha(root.ink, 0.07)
        border.width: 1
        border.color: Qt.alpha(root.ink, 0.09)
    }

    // round icon button: blue while on
    component Disc: Rectangle {
        id: disc
        property string iconName
        property bool on
        property bool enabledState: true
        signal clicked
        implicitWidth: Kirigami.Units.gridUnit * 1.9
        implicitHeight: implicitWidth
        radius: width / 2
        color: on ? root.accent : Qt.alpha(root.ink, discMouse.containsMouse && enabledState ? 0.2 : 0.13)
        opacity: enabledState ? 1 : 0.45
        Behavior on color { ColorAnimation { duration: 140 } }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Kirigami.Units.iconSizes.small; height: width
            source: disc.iconName
            isMask: true
            color: disc.on ? "white" : root.ink
        }
        MouseArea {
            id: discMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: disc.enabledState
            cursorShape: Qt.PointingHandCursor
            onClicked: disc.clicked()
        }
    }

    // icon toggles; the text opens the matching settings page
    component ToggleRow: Item {
        id: tr
        property string iconName
        property string title
        property string subtitle
        property bool on
        property bool available: true
        property bool toggleable: true
        property string settingsModule
        signal toggled
        implicitHeight: Kirigami.Units.gridUnit * 2.1

        RowLayout {
            anchors.fill: parent
            spacing: Kirigami.Units.smallSpacing * 2
            Disc {
                iconName: tr.iconName
                on: tr.on
                enabledState: tr.available && tr.toggleable
                onClicked: tr.toggled()
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                opacity: tr.available ? 1 : 0.5
                PC3.Label { Layout.fillWidth: true; text: tr.title; font.weight: Font.DemiBold; elide: Text.ElideRight }
                PC3.Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: tr.subtitle
                    font: Kirigami.Theme.smallFont
                    opacity: 0.6
                    elide: Text.ElideRight
                }
            }
        }
        MouseArea {
            x: Kirigami.Units.gridUnit * 2.4
            width: parent.width - x
            height: parent.height
            enabled: tr.settingsModule !== ""
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openSettings(tr.settingsModule)
        }
    }

    // macOS-style thick slider with the icon inside the track
    component FatSlider: Item {
        id: fs
        property real value
        property string iconName
        readonly property bool pressed: fsMouse.pressed
        signal moved(real v)
        implicitHeight: Kirigami.Units.gridUnit * 1.35

        Rectangle {
            id: track
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(root.ink, 0.14)
            Rectangle {
                width: Math.max(parent.height, parent.width * fs.value)
                height: parent.height
                radius: height / 2
                color: Qt.alpha(root.ink, 0.92)
            }
            Kirigami.Icon {
                x: Math.round((parent.height - width) / 2) + 2
                anchors.verticalCenter: parent.verticalCenter
                width: Kirigami.Units.iconSizes.small; height: width
                source: fs.iconName
                isMask: true
                // dark on the filled part, light on the empty track
                color: fs.value * track.width > parent.height ? Kirigami.Theme.backgroundColor : root.ink
            }
        }
        MouseArea {
            id: fsMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function set(m) { fs.moved(Math.max(0, Math.min(1, m.x / width))); }
            onPressed: m => set(m)
            onPositionChanged: m => { if (pressed) set(m); }
            onWheel: w => fs.moved(Math.max(0, Math.min(1, fs.value + (w.angleDelta.y > 0 ? 0.05 : -0.05))))
        }
    }

    component QuickButton: ColumnLayout {
        id: qb
        property string iconName
        property string label
        property bool on
        signal clicked
        spacing: Kirigami.Units.smallSpacing
        Disc {
            Layout.alignment: Qt.AlignHCenter
            iconName: qb.iconName
            on: qb.on
            onClicked: qb.clicked()
        }
        PC3.Label {
            Layout.alignment: Qt.AlignHCenter
            text: qb.label
            font: Kirigami.Theme.smallFont
            opacity: 0.75
        }
    }

    // ---- the Control Center panel ----
    fullRepresentation: ColumnLayout {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        Layout.minimumWidth: Kirigami.Units.gridUnit * 22
        spacing: Kirigami.Units.largeSpacing

        // connectivity on the left, toggles on the right
        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing

            Tile {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.fillHeight: true
                implicitHeight: conn.implicitHeight + Kirigami.Units.largeSpacing * 2
                ColumnLayout {
                    id: conn
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.smallSpacing
                    ToggleRow {
                        Layout.fillWidth: true
                        iconName: "network-wireless-symbolic"
                        title: "Wi-Fi"
                        subtitle: !root.wifiDevice ? "No adapter" : !root.wifiOn ? "Off" : (root.wifiName || "Not Connected")
                        on: root.wifiDevice && root.wifiOn
                        available: root.wifiDevice
                        settingsModule: "kcm_networkmanagement"
                        onToggled: {
                            root.wifiOn = !root.wifiOn;
                            exec.run("nmcli radio wifi " + (root.wifiOn ? "on" : "off"));
                        }
                    }
                    ToggleRow {
                        Layout.fillWidth: true
                        iconName: "network-bluetooth-symbolic"
                        title: "Bluetooth"
                        subtitle: !root.btDevice ? "No adapter" : !root.btOn ? "Off" : (root.btConnected || "On")
                        on: root.btOn
                        available: root.btDevice
                        settingsModule: "kcm_bluetooth"
                        onToggled: {
                            root.btOn = !root.btOn;
                            exec.run("bluetoothctl power " + (root.btOn ? "on" : "off"));
                        }
                    }
                    ToggleRow {
                        Layout.fillWidth: true
                        iconName: "network-wired-symbolic"
                        title: "Ethernet"
                        subtitle: root.ethState.startsWith("connected") ? "Connected" : (root.ethState ? "Disconnected" : "No adapter")
                        on: root.ethState.startsWith("connected")
                        toggleable: false
                        settingsModule: "kcm_networkmanagement"
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                spacing: Kirigami.Units.largeSpacing
                Repeater {
                    model: [
                        { icon: "notifications-disabled-symbolic", title: "Focus", sub: () => root.focusOn ? "Do Not Disturb" : "Off", on: () => root.focusOn, act: () => root.toggleFocus(), kcm: "kcm_notifications" },
                        { icon: "redshift-status-on", title: "Night Light", sub: () => root.nightLight ? "On" : "Off", on: () => root.nightLight, act: () => root.toggleNightLight(), kcm: "kcm_nightlight" },
                        { icon: "system-suspend-inhibited", title: "Keep Awake", sub: () => root.keepAwake ? "Screen stays on" : "Off", on: () => root.keepAwake, act: () => root.toggleKeepAwake(), kcm: "" }
                    ]
                    Tile {
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: tile.implicitHeight + Kirigami.Units.smallSpacing * 2
                        ToggleRow {
                            id: tile
                            anchors.fill: parent
                            anchors.leftMargin: Kirigami.Units.largeSpacing
                            anchors.rightMargin: Kirigami.Units.largeSpacing
                            iconName: modelData.icon
                            title: modelData.title
                            // the functions read root's properties, so these stay live
                            subtitle: { root.focusOn; root.nightLight; root.keepAwake; return modelData.sub(); }
                            on: { root.focusOn; root.nightLight; root.keepAwake; return modelData.on(); }
                            settingsModule: modelData.kcm
                            onToggled: modelData.act()
                        }
                    }
                }
            }
        }

        // quick actions
        Tile {
            Layout.fillWidth: true
            implicitHeight: quick.implicitHeight + Kirigami.Units.largeSpacing * 2
            RowLayout {
                id: quick
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                QuickButton {
                    Layout.fillWidth: true
                    iconName: "camera-photo-symbolic"
                    label: "Screenshot"
                    onClicked: root.launch("sleep 0.3; spectacle -r")
                }
                QuickButton {
                    Layout.fillWidth: true
                    iconName: root.micMuted ? "microphone-sensitivity-muted-symbolic" : "audio-input-microphone-symbolic"
                    label: root.micMuted ? "Mic Off" : "Mic On"
                    on: !root.micMuted
                    onClicked: {
                        root.micMuted = !root.micMuted;
                        exec.run("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ " + (root.micMuted ? 1 : 0));
                    }
                }
                QuickButton {
                    Layout.fillWidth: true
                    iconName: "system-lock-screen-symbolic"
                    label: "Lock"
                    onClicked: root.launch("loginctl lock-session")
                }
                QuickButton {
                    Layout.fillWidth: true
                    iconName: "preferences-system-symbolic"
                    label: "Settings"
                    onClicked: root.launch("systemsettings")
                }
            }
        }

        // display
        Tile {
            Layout.fillWidth: true
            implicitHeight: displayCol.implicitHeight + Kirigami.Units.largeSpacing * 2
            ColumnLayout {
                id: displayCol
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing
                RowLayout {
                    PC3.Label { text: "Display"; font.weight: Font.DemiBold; Layout.fillWidth: true }
                    PC3.Label { text: Math.round(brightnessSlider.value * 100) + "%"; opacity: 0.6; font: Kirigami.Theme.smallFont }
                }
                FatSlider {
                    id: brightnessSlider
                    Layout.fillWidth: true
                    iconName: "brightness-high-symbolic"
                    value: root.brightness
                    onPressedChanged: root.brightnessDragging = pressed
                    onMoved: v => {
                        root.brightness = v;
                        const b = Math.max(1, Math.round(v * root.maxBrightness));
                        exec.run("qdbus6 org.kde.ScreenBrightness /org/kde/ScreenBrightness/display0 org.kde.ScreenBrightness.Display.SetBrightness " + b + " 1");
                    }
                }
            }
        }

        // sound: volume and where it plays
        Tile {
            Layout.fillWidth: true
            implicitHeight: soundCol.implicitHeight + Kirigami.Units.largeSpacing * 2
            ColumnLayout {
                id: soundCol
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing
                RowLayout {
                    PC3.Label { text: "Sound"; font.weight: Font.DemiBold; Layout.fillWidth: true }
                    PC3.Label { text: root.muted ? "Muted" : Math.round(volumeSlider.value * 100) + "%"; opacity: 0.6; font: Kirigami.Theme.smallFont }
                }
                FatSlider {
                    id: volumeSlider
                    Layout.fillWidth: true
                    iconName: root.muted || root.volume === 0 ? "audio-volume-muted-symbolic"
                            : root.volume < 0.34 ? "audio-volume-low-symbolic"
                            : root.volume < 0.67 ? "audio-volume-medium-symbolic" : "audio-volume-high-symbolic"
                    value: root.volume
                    onPressedChanged: root.volumeDragging = pressed
                    onMoved: v => {
                        root.volume = v;
                        root.muted = false;
                        exec.run("wpctl set-mute @DEFAULT_AUDIO_SINK@ 0; wpctl set-volume @DEFAULT_AUDIO_SINK@ " + v.toFixed(2));
                    }
                }
                // output picker
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: Kirigami.Units.smallSpacing
                    visible: root.sinks.length > 1
                    spacing: Kirigami.Units.smallSpacing
                    Repeater {
                        model: root.sinks
                        Rectangle {
                            id: chip
                            required property var modelData
                            readonly property bool current: modelData.name === root.defaultSink
                            width: chipRow.implicitWidth + Kirigami.Units.largeSpacing * 2
                            height: Kirigami.Units.gridUnit * 1.5
                            radius: height / 2
                            color: current ? root.accent : Qt.alpha(root.ink, chipMouse.containsMouse ? 0.18 : 0.1)
                            RowLayout {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: Kirigami.Units.smallSpacing
                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Layout.preferredWidth
                                    source: root.sinkIcon(chip.modelData)
                                    isMask: true
                                    color: chip.current ? "white" : root.ink
                                }
                                PC3.Label {
                                    text: root.sinkLabel(chip.modelData)
                                    font: Kirigami.Theme.smallFont
                                    color: chip.current ? "white" : root.ink
                                }
                            }
                            MouseArea {
                                id: chipMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.defaultSink = chip.modelData.name;
                                    exec.run("pactl set-default-sink " + chip.modelData.name);
                                }
                            }
                        }
                    }
                }
            }
        }

        // Now Playing
        Tile {
            visible: root.hasMedia
            Layout.fillWidth: true
            implicitHeight: media.implicitHeight + Kirigami.Units.largeSpacing * 2
            ColumnLayout {
                id: media
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing * 2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    Item {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 3
                        Layout.preferredHeight: Layout.preferredWidth
                        Image {
                            id: art
                            anchors.fill: parent
                            source: root.player ? root.player.artUrl : ""
                            fillMode: Image.PreserveAspectCrop
                            visible: false
                            asynchronous: true
                        }
                        Rectangle { id: artMask; anchors.fill: parent; radius: 8; visible: false; layer.enabled: true }
                        MultiEffect {
                            anchors.fill: parent
                            source: art
                            maskEnabled: true
                            maskSource: artMask
                            visible: art.status === Image.Ready
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: 8
                            color: Qt.alpha(root.ink, 0.1)
                            visible: art.status !== Image.Ready
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: parent.width * 0.5; height: width
                                source: root.player && root.player.iconName ? root.player.iconName : "media-default-album"
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (root.player && root.player.canRaise) { root.expanded = false; root.player.Raise(); }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        PC3.Label { Layout.fillWidth: true; text: root.player ? root.player.track : ""; font.weight: Font.DemiBold; elide: Text.ElideRight }
                        PC3.Label { Layout.fillWidth: true; text: root.player ? (root.player.artist || root.player.identity) : ""; opacity: 0.6; elide: Text.ElideRight }
                        PC3.Label {
                            Layout.fillWidth: true
                            visible: !!root.player && root.player.identity !== ""
                            text: root.player ? root.player.identity : ""
                            font: Kirigami.Theme.smallFont
                            opacity: 0.4
                            elide: Text.ElideRight
                        }
                    }
                }

                // progress
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: !!root.player && root.player.length > 0
                    spacing: 2
                    Rectangle {
                        id: progressTrack
                        Layout.fillWidth: true
                        implicitHeight: 4
                        radius: 2
                        color: Qt.alpha(root.ink, 0.15)
                        Rectangle {
                            height: parent.height
                            radius: 2
                            color: Qt.alpha(root.ink, 0.85)
                            width: root.player && root.player.length > 0 ? parent.width * Math.min(1, root.player.position / root.player.length) : 0
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            enabled: !!root.player && root.player.canSeek
                            cursorShape: Qt.PointingHandCursor
                            onClicked: m => {
                                root.player.position = root.player.length * Math.max(0, Math.min(1, (m.x - 6) / progressTrack.width));
                                root.player.updatePosition();
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        PC3.Label { text: root.player ? root.fmtTime(root.player.position) : ""; font: Kirigami.Theme.smallFont; opacity: 0.5; Layout.fillWidth: true }
                        PC3.Label { text: root.player ? "-" + root.fmtTime(root.player.length - root.player.position) : ""; font: Kirigami.Theme.smallFont; opacity: 0.5 }
                    }
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: Kirigami.Units.gridUnit
                    PC3.ToolButton {
                        icon.name: "media-skip-backward"
                        enabled: !!root.player && root.player.canGoPrevious
                        onClicked: root.player.Previous()
                    }
                    Disc {
                        iconName: root.playing ? "media-playback-pause" : "media-playback-start"
                        on: true
                        enabledState: !!root.player && root.player.canControl
                        onClicked: root.player.PlayPause()
                    }
                    PC3.ToolButton {
                        icon.name: "media-skip-forward"
                        enabled: !!root.player && root.player.canGoNext
                        onClicked: root.player.Next()
                    }
                }
            }
        }
    }
}
