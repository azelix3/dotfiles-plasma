import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        filterByScreen: false
        filterByVirtualDesktop: false
        filterByActivity: false
        onActiveTaskChanged: root.refresh()
        onDataChanged: root.refresh()
        onCountChanged: root.refresh()
    }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
        function run(cmd) { connectSource(cmd); }
    }

    // With nothing focused the desktop "app" is the file manager, like Finder on macOS
    readonly property bool onDesktop: !tasks.activeTask.valid
    property string appName: "Finder"

    function refresh() {
        if (!tasks.activeTask.valid) {
            appName = "Finder";
            return;
        }
        appName = tasks.data(tasks.activeTask, TaskManager.AbstractTasksModel.AppName)
               || tasks.data(tasks.activeTask, Qt.DisplayRole) || "";
    }
    Component.onCompleted: refresh()

    function forEachWindow(fn) {
        for (let i = 0; i < tasks.count; ++i) {
            const idx = tasks.index(i, 0);
            if (tasks.data(idx, TaskManager.AbstractTasksModel.IsWindow))
                fn(idx);
        }
    }
    function hideOthers() {
        forEachWindow(idx => {
            if (!tasks.data(idx, TaskManager.AbstractTasksModel.IsActive)
                    && !tasks.data(idx, TaskManager.AbstractTasksModel.IsMinimized))
                tasks.requestToggleMinimized(idx);
        });
    }
    function showAll() {
        forEachWindow(idx => {
            if (tasks.data(idx, TaskManager.AbstractTasksModel.IsMinimized))
                tasks.requestToggleMinimized(idx);
        });
    }

    fullRepresentation: Item {
        id: button

        // PlasmaExtras.Menu.Status: Opening = 0, Open = 1
        readonly property bool menuOpen: menu.status === 0 || menu.status === 1

        Layout.fillHeight: true
        Layout.minimumWidth: label.implicitWidth + Kirigami.Units.largeSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: parent.height - 6
            radius: height / 2
            color: Kirigami.Theme.textColor
            opacity: button.menuOpen ? 0.14 : 0
        }

        PC3.Label {
            id: label
            anchors.centerIn: parent
            text: root.appName
            font.weight: Font.Bold
        }

        MouseArea {
            anchors.fill: parent
            onPressed: menu.openRelative()
        }

        PlasmaExtras.Menu {
            id: menu
            visualParent: button
            placement: PlasmaExtras.Menu.BottomPosedLeftAlignedPopup

            PlasmaExtras.MenuItem {
                visible: root.onDesktop
                text: "New Finder Window"
                onClicked: exec.run("setsid -f dolphin")
            }
            PlasmaExtras.MenuItem {
                visible: !root.onDesktop
                text: "Hide " + root.appName
                onClicked: tasks.requestToggleMinimized(tasks.activeTask)
            }
            PlasmaExtras.MenuItem { text: "Hide Others"; onClicked: root.hideOthers() }
            PlasmaExtras.MenuItem { text: "Show All"; onClicked: root.showAll() }
            PlasmaExtras.MenuItem { separator: true; visible: !root.onDesktop }
            PlasmaExtras.MenuItem {
                visible: !root.onDesktop
                text: "Quit " + root.appName
                onClicked: tasks.requestClose(tasks.activeTask)
            }
        }
    }
}
