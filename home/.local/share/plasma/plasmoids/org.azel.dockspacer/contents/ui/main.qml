import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.constraintHints: Plasmoid.CanFillArea
    preferredRepresentation: fullRepresentation

    Layout.fillWidth: true
    Layout.fillHeight: true

    // applications:foo.desktop for installed apps (what the task manager itself stores), file URL otherwise
    function launcherFor(url) {
        const s = url.toString();
        if (!s.endsWith(".desktop")) return "";
        if (/\/(applications)\/[^/]+\.desktop$/.test(s))
            return "applications:" + s.substring(s.lastIndexOf("/") + 1);
        return s;
    }

    // pin through the task manager's own live settings, the same path its "Pin to Task Manager" uses
    function pin(launchers) {
        const tm = Plasmoid.containment.applets.find(a =>
            ["org.azel.dock", "org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"].includes(a.pluginName));
        if (!tm) return;
        const cur = Array.from(tm.configuration.launchers);
        for (const l of launchers) if (!cur.includes(l)) cur.push(l);
        tm.configuration.launchers = cur;
    }

    fullRepresentation: Item {
        Layout.fillWidth: true
        Layout.fillHeight: true

        DropArea {
            anchors.fill: parent
            onDropped: (drop) => {
                if (!drop.hasUrls) return;
                const l = drop.urls.map(root.launcherFor).filter(x => x);
                if (l.length) {
                    root.pin(l);
                    drop.acceptProposedAction();
                }
            }
        }
    }
}
