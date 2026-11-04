import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

// A pin button for the panel: lists the system tray's entries and pins
// (always shown) or unpins (behind the arrow) each one.
PlasmoidItem {
    id: root

    readonly property string helper: Qt.resolvedUrl("../code/traypins.sh").toString().replace("file://", "")

    property var hidden: []
    property var shown: []

    // Plasma's own tray entries worth offering; app icons come from the status notifier engine
    readonly property var builtins: [
        { id: "org.kde.plasma.networkmanagement", title: "Network", icon: "network-wired-activated-symbolic" },
        { id: "org.kde.plasma.volume", title: "Volume", icon: "audio-volume-high-symbolic" },
        { id: "org.kde.plasma.bluetooth", title: "Bluetooth", icon: "preferences-system-bluetooth-symbolic" },
        { id: "org.kde.plasma.notifications", title: "Notifications", icon: "notifications-symbolic" },
        { id: "org.kde.plasma.mediacontroller", title: "Media Player", icon: "media-playback-start-symbolic" },
        { id: "org.kde.plasma.clipboard", title: "Clipboard", icon: "edit-paste-symbolic" },
        { id: "org.kde.plasma.battery", title: "Power Management", icon: "speedometer-symbolic" },
        { id: "org.kde.kdeconnect", title: "KDE Connect", icon: "kdeconnect-tray-symbolic" }
    ]

    // Electron apps report their raw ID as the title; give the common ones real names
    readonly property var knownNames: ({ "discord": "Discord", "tidal-hifi": "TIDAL", "spotify": "Spotify", "steam": "Steam" })
    function prettyTitle(id, title) {
        const base = id.replace(/_status_icon_\d+$/, "");
        if (title && title !== id) return title;
        return knownNames[base.toLowerCase()] || base;
    }
    function iconFor(id, icon) {
        if (icon) return icon;
        const base = id.replace(/_status_icon_\d+$/, "").toLowerCase();
        return base === "tidal-hifi" ? "com.mastermindzh.tidal-hifi" : base;
    }

    function run(args) {
        shell.connectSource("bash '" + helper + "' " + args);
    }
    function refresh() { run("get"); }
    function isPinned(id) { return hidden.indexOf(id) === -1; }
    function setPinned(id, pin) {
        // update the switch immediately; the helper's reply confirms it
        if (pin) { hidden = hidden.filter(x => x !== id); shown = shown.concat([id]); }
        else { shown = shown.filter(x => x !== id); hidden = hidden.concat([id]); }
        run((pin ? "pin " : "unpin ") + "'" + id.replace(/'/g, "") + "'");
    }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            try {
                const state = JSON.parse((data["stdout"] || "").trim());
                root.hidden = state.hidden || [];
                root.shown = state.shown || [];
                if (state.items) root.items = state.items;
            } catch (e) {
                console.warn("traypins: unexpected helper output", data["stdout"], data["stderr"]);
            }
        }
    }

    // apps currently showing a tray icon (filled in by the helper)
    property var items: []

    readonly property var entries: {
        const list = items.map(i => ({ id: i.id, title: prettyTitle(i.id, i.title), icon: iconFor(i.id, i.icon) }));
        list.sort((a, b) => a.title.localeCompare(b.title));
        return list.concat(builtins);
    }

    onExpandedChanged: if (expanded) refresh()
    Component.onCompleted: refresh()

    Plasmoid.icon: "window-pin-symbolic"
    Plasmoid.title: "Tray Pins"
    toolTipMainText: "Tray Pins"
    toolTipSubText: "Choose which tray icons stay visible"

    compactRepresentation: MouseArea {
        onClicked: root.expanded = !root.expanded
        hoverEnabled: true
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.height) * 0.75
            height: width
            source: "window-pin-symbolic"
            active: parent.containsMouse
        }
    }

    fullRepresentation: ColumnLayout {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 16
        Layout.preferredHeight: Math.min(Kirigami.Units.gridUnit * 24, implicitHeight)
        spacing: Kirigami.Units.smallSpacing

        Kirigami.Heading {
            level: 4
            text: "Pinned tray icons"
            Layout.leftMargin: Kirigami.Units.smallSpacing
        }
        PC3.Label {
            text: "Pinned icons stay next to the arrow; the rest live in its pop-up."
            wrapMode: Text.WordWrap
            opacity: 0.7
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.smallSpacing
        }

        PC3.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            ListView {
                model: root.entries
                spacing: 2
                delegate: PC3.ItemDelegate {
                    id: row
                    required property var modelData
                    width: ListView.view.width
                    onClicked: root.setPinned(modelData.id, !root.isPinned(modelData.id))
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.smallSpacing * 2
                        Kirigami.Icon {
                            source: row.modelData.icon
                            Layout.preferredWidth: Kirigami.Units.iconSizes.small
                            Layout.preferredHeight: Layout.preferredWidth
                        }
                        PC3.Label {
                            text: row.modelData.title
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        PC3.Switch {
                            id: pinSwitch
                            checked: root.isPinned(row.modelData.id)
                            onToggled: {
                                root.setPinned(row.modelData.id, checked);
                                checked = Qt.binding(() => root.isPinned(row.modelData.id));
                            }
                        }
                    }
                }
            }
        }
    }
}
