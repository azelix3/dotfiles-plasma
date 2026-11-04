import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    fullRepresentation: Item {
        readonly property bool horizontal: Plasmoid.formFactor !== PlasmaCore.Types.Vertical
        // only claim the length; filling the thickness (instead of copying the panel's size)
        // keeps the separator from pinning the panel's minimum thickness at its current height
        implicitWidth: horizontal ? 13 : 0
        implicitHeight: horizontal ? 0 : 13
        Layout.fillWidth: !horizontal
        Layout.fillHeight: horizontal

        Rectangle {
            anchors.centerIn: parent
            width: parent.horizontal ? 1 : parent.width * 0.6
            height: parent.horizontal ? parent.height * 0.6 : 1
            color: "white"
            opacity: 0.45
        }
    }
}
