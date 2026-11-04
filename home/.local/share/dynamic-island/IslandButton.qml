import QtQuick
import org.kde.kirigami as Kirigami

Item {
    id: btn
    property string icon
    property real size: 22
    signal clicked()

    width: size + 10; height: width
    opacity: enabled ? 1 : 0.4

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: "white"
        opacity: !btn.enabled ? 0 : mouse.pressed ? 0.25 : mouse.containsMouse ? 0.12 : 0
        Behavior on opacity { NumberAnimation { duration: 120 } }
    }
    Kirigami.Icon {
        anchors.centerIn: parent
        width: btn.size; height: width
        source: btn.icon
        isMask: true
        color: "white"
        scale: mouse.pressed ? 0.88 : 1
        Behavior on scale { NumberAnimation { duration: 100 } }
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: btn.clicked()
    }
}
