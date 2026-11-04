import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

// A fixed-width empty gap, e.g. before the dock's first icon.
PlasmoidItem {
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    preferredRepresentation: fullRepresentation

    readonly property real gap: Kirigami.Units.smallSpacing * 2

    fullRepresentation: Item {
        Layout.minimumWidth: gap
        Layout.preferredWidth: gap
        Layout.maximumWidth: gap
        Layout.fillHeight: true
    }
}
