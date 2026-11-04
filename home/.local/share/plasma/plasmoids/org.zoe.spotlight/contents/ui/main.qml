import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
        function run(cmd) { connectSource(cmd); }
    }

    fullRepresentation: Item {
        id: button
        Layout.fillHeight: true
        Layout.minimumWidth: Kirigami.Units.gridUnit * 1.8
        Layout.preferredWidth: Layout.minimumWidth

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(button.height * 0.68)
            height: width
            source: "system-search-symbolic"
            isMask: true
            color: Kirigami.Theme.textColor
        }

        MouseArea {
            anchors.fill: parent
            onClicked: exec.run("qdbus6 org.kde.krunner /App org.kde.krunner.App.toggleDisplay")
        }
    }
}
