import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

// A static MacBook camera notch: black, fixed size, flush with the top edge and
// centred on the screen no matter where the layout puts this widget.
PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    fullRepresentation: Item {
        id: notch

        readonly property real notchWidth: Kirigami.Units.gridUnit * 11
        readonly property real fillet: Math.round(height * 0.22)
        property real topGap: 0
        property real windowHeight: height
        property real centerShift: 0

        // slides up out of sight along with the dynamic island while a window is
        // maximized or fullscreen; the island draws itself when it's brought back down
        property bool tucked: false
        property real slide: tucked ? 1 : 0
        Behavior on slide { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }

        TaskManager.VirtualDesktopInfo { id: desktops }
        TaskManager.ActivityInfo { id: activities }
        TaskManager.TasksModel {
            id: tasks
            groupMode: TaskManager.TasksModel.GroupDisabled
            filterByScreen: true
            screenGeometry: Plasmoid.containment.screenGeometry
            filterByVirtualDesktop: true
            virtualDesktop: desktops.currentDesktop
            filterByActivity: true
            activity: activities.currentActivity

            onDataChanged: Qt.callLater(notch.updateTucked)
            onRowsInserted: Qt.callLater(notch.updateTucked)
            onRowsRemoved: Qt.callLater(notch.updateTucked)
            onModelReset: Qt.callLater(notch.updateTucked)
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

        Layout.minimumWidth: notchWidth
        Layout.preferredWidth: notchWidth
        Layout.maximumWidth: notchWidth
        Layout.fillHeight: true

        // On narrow screens (e.g. 1280x1080 while gaming) the full global menu runs under
        // the island, so collapse it into its single-button mode until there's room again.
        readonly property bool narrowScreen: Plasmoid.containment.screenGeometry.width < 1600
        function syncMenu() {
            const menu = Plasmoid.containment.applets.find(a => a.pluginName === "org.kde.plasma.appmenu");
            if (menu && menu.configuration.compactView !== narrowScreen)
                menu.configuration.compactView = narrowScreen;
        }
        onNarrowScreenChanged: syncMenu()
        Component.onCompleted: syncMenu()

        function reposition() {
            const win = notch.Window.window;
            if (!win)
                return;
            const p = notch.mapToItem(null, 0, 0);
            topGap = Math.max(0, p.y);
            windowHeight = win.height;
            centerShift = Math.round(win.width / 2 - (p.x + notch.width / 2));
        }

        // The panel moves us around as other widgets resize; keep re-centring
        Timer {
            interval: 300
            running: true
            repeat: true
            triggeredOnStart: true
            onTriggered: notch.reposition()
        }

        Item {
            id: body
            x: notch.centerShift
            y: -notch.topGap - notch.slide * (notch.windowHeight + 2)
            width: notch.notchWidth
            height: notch.windowHeight

            Rectangle {
                anchors.fill: parent
                color: "black"
                topLeftRadius: 0
                topRightRadius: 0
                bottomLeftRadius: height * 0.3
                bottomRightRadius: height * 0.3
                antialiasing: true
            }

            // Concave fillets where the notch meets the top edge
            Shape {
                x: -notch.fillet
                width: notch.fillet; height: notch.fillet
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "black"; strokeWidth: -1
                    startX: 0; startY: 0
                    PathLine { x: notch.fillet; y: 0 }
                    PathLine { x: notch.fillet; y: notch.fillet }
                    PathArc { x: 0; y: 0; radiusX: notch.fillet; radiusY: notch.fillet; direction: PathArc.Counterclockwise }
                }
            }
            Shape {
                x: body.width
                width: notch.fillet; height: notch.fillet
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "black"; strokeWidth: -1
                    startX: notch.fillet; startY: 0
                    PathLine { x: 0; y: 0 }
                    PathLine { x: 0; y: notch.fillet }
                    PathArc { x: notch.fillet; y: 0; radiusX: notch.fillet; radiusY: notch.fillet; direction: PathArc.Clockwise }
                }
            }
        }
    }
}
