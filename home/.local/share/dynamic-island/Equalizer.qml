import QtQuick

// Fake spectrum bars for the live activity; they settle flat when paused.
// Bars fade from colorA (left) to colorB (right), each bar also fading slightly towards its top.
Row {
    id: eq
    property bool active: false
    property color colorA: "white"
    property color colorB: colorA
    spacing: 2

    function mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    Repeater {
        id: bars
        model: 4
        Rectangle {
            id: bar
            required property int index
            readonly property real t: index / Math.max(1, bars.count - 1)
            property color base: eq.mix(eq.colorA, eq.colorB, t)
            Behavior on base { ColorAnimation { duration: 600; easing.type: Easing.OutCubic } }
            anchors.bottom: parent.bottom
            width: 3; radius: 1.5
            gradient: Gradient {
                GradientStop { position: 0; color: eq.mix(bar.base, eq.colorB, 0.5) }
                GradientStop { position: 1; color: bar.base }
            }
            height: eq.height * 0.25
            Behavior on height { NumberAnimation { duration: 180; easing.type: Easing.InOutQuad } }
            Timer {
                interval: 190 + index * 37
                running: eq.active
                repeat: true
                onTriggered: parent.height = eq.height * (0.25 + Math.random() * 0.75)
                onRunningChanged: if (!running) parent.height = eq.height * 0.25
            }
        }
    }
}
