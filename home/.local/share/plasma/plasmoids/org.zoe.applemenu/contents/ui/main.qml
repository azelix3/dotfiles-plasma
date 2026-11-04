import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.coreaddons as KCoreAddons

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    KCoreAddons.KUser { id: kuser }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
        function run(cmd) { connectSource(cmd); }
    }

    function promptSession(kind) {
        exec.run("qdbus6 org.kde.LogoutPrompt /LogoutPrompt org.kde.LogoutPrompt." + kind);
    }

    fullRepresentation: Item {
        id: button

        // PlasmaExtras.Menu.Status: Opening = 0, Open = 1
        readonly property bool menuOpen: menu.status === 0 || menu.status === 1

        Layout.fillHeight: true
        Layout.minimumWidth: Kirigami.Units.gridUnit * 2.2
        Layout.preferredWidth: Layout.minimumWidth

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: parent.height - 6
            radius: height / 2
            color: Kirigami.Theme.textColor
            opacity: button.menuOpen ? 0.14 : 0
        }

        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(button.height * 0.58)
            height: width
            source: Qt.resolvedUrl("../images/arch.svg")
            isMask: true
            color: Kirigami.Theme.textColor
        }

        MouseArea {
            anchors.fill: parent
            onPressed: menu.openRelative()
        }

        PlasmaExtras.Menu {
            id: menu
            visualParent: button
            placement: PlasmaExtras.Menu.BottomPosedLeftAlignedPopup

            PlasmaExtras.MenuItem { text: "About This Computer"; onClicked: exec.run("setsid -f kinfocenter") }
            PlasmaExtras.MenuItem { separator: true }
            PlasmaExtras.MenuItem { text: "System Settings…"; onClicked: exec.run("setsid -f systemsettings") }
            PlasmaExtras.MenuItem { text: "App Store…"; onClicked: exec.run("setsid -f plasma-discover") }
            PlasmaExtras.MenuItem { separator: true }
            PlasmaExtras.MenuItem { text: "Force Quit…"; onClicked: exec.run("qdbus6 org.kde.KWin /KWin org.kde.KWin.killWindow") }
            PlasmaExtras.MenuItem { separator: true }
            PlasmaExtras.MenuItem { text: "Sleep"; onClicked: exec.run("systemctl suspend") }
            PlasmaExtras.MenuItem { text: "Restart…"; onClicked: root.promptSession("promptReboot") }
            PlasmaExtras.MenuItem { text: "Shut Down…"; onClicked: root.promptSession("promptShutDown") }
            PlasmaExtras.MenuItem { separator: true }
            PlasmaExtras.MenuItem { text: "Lock Screen"; onClicked: exec.run("loginctl lock-session") }
            PlasmaExtras.MenuItem {
                text: "Log Out " + (kuser.fullName || kuser.loginName) + "…"
                onClicked: root.promptSession("promptLogout")
            }
        }
    }
}
