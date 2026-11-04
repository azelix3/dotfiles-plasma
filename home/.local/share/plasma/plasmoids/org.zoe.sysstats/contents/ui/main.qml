import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.kitemmodels as KItemModels
import org.kde.quickcharts as Charts
import org.kde.ksysguard.sensors as Sensors
import org.kde.ksysguard.process as Process

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    readonly property color ink: "white"
    readonly property color dim: Qt.rgba(1, 1, 1, 0.62)
    readonly property color blue: "#0A84FF"
    readonly property color purple: "#BF5AF2"
    readonly property color teal: "#40C8E0"
    readonly property color green: "#30D158"
    readonly property color yellow: "#FFB340"
    readonly property color red: "#FF453A"

    // "cpu" or "memory": what the task list is sorted by
    property string sortBy: "cpu"

    Sensors.Sensor { id: cpu; sensorId: "cpu/all/usage"; updateRateLimit: 1500 }
    // per-app usage comes per core (a busy game reads 300%); divide by the logical CPU count so it
    // shares a scale with the CPU total above
    Sensors.Sensor { id: cpuThreads; sensorId: "cpu/all/coreCount" }
    readonly property int threads: Math.max(1, cpuThreads.value || 1)
    Sensors.Sensor { id: cpuTemp; sensorId: "cpu/all/averageTemperature"; updateRateLimit: 1500 }
    Sensors.Sensor { id: gpu; sensorId: "gpu/gpu0/usage"; updateRateLimit: 1500 }
    Sensors.Sensor { id: gpuTemp; sensorId: "gpu/gpu0/temperature"; updateRateLimit: 1500 }
    Sensors.Sensor { id: gpuHot; sensorId: "gpu/gpu0/temp2"; updateRateLimit: 1500 }
    Sensors.Sensor { id: vram; sensorId: "gpu/gpu0/usedVram"; updateRateLimit: 1500 }
    Sensors.Sensor { id: vramTotal; sensorId: "gpu/gpu0/totalVram"; updateRateLimit: 30000 }
    Sensors.Sensor { id: mem; sensorId: "memory/physical/usedPercent"; updateRateLimit: 1500 }
    Sensors.Sensor { id: memUsed; sensorId: "memory/physical/used"; updateRateLimit: 1500 }
    Sensors.Sensor { id: memTotal; sensorId: "memory/physical/total"; updateRateLimit: 30000 }
    Sensors.Sensor { id: down; sensorId: "network/all/download"; updateRateLimit: 1500 }
    Sensors.Sensor { id: up; sensorId: "network/all/upload"; updateRateLimit: 1500 }

    function level(v, warn, crit) { return v >= crit ? red : v >= warn ? yellow : green; }
    function gb(bytes) { return ((bytes || 0) / 1073741824).toFixed(1); }
    function rate(bytes) {
        const v = bytes || 0;
        if (v >= 1048576) return (v / 1048576).toFixed(1) + " MB/s";
        if (v >= 1024) return Math.round(v / 1024) + " KB/s";
        return Math.round(v) + " B/s";
    }
    readonly property real gpuTempValue: (gpuTemp.value || 0) > 0 ? gpuTemp.value : (gpuHot.value || 0)
    readonly property real vramPercent: (vramTotal.value || 0) > 0 ? 100 * (vram.value || 0) / vramTotal.value : 0

    // ---------- one metric row: label, big value, detail, sparkline ----------
    component Metric: RowLayout {
        id: metric
        property string label
        property string reading
        property string detail
        property color detailColor: root.dim
        property real value: 0          // 0..100, drives the graph
        property color tint: root.blue
        spacing: Kirigami.Units.smallSpacing * 1.5
        Layout.fillWidth: true

        PC3.Label {
            text: metric.label
            color: root.dim
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.weight: Font.DemiBold
            font.letterSpacing: 0.5
            Layout.preferredWidth: Kirigami.Units.gridUnit * 2.1
        }
        PC3.Label {
            text: metric.reading
            color: root.ink
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
            horizontalAlignment: Text.AlignRight
            Layout.preferredWidth: Kirigami.Units.gridUnit * 2.3
        }
        PC3.Label {
            text: metric.detail
            color: metric.detailColor
            font.pointSize: Kirigami.Theme.smallFont.pointSize
            font.features: { "tnum": 1 }
            Layout.preferredWidth: Kirigami.Units.gridUnit * 3.6
            elide: Text.ElideRight
        }
        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Kirigami.Units.gridUnit * 1.2

            Rectangle {
                anchors.fill: parent
                radius: 5
                color: Qt.rgba(1, 1, 1, 0.07)
            }
            Charts.LineChart {
                anchors.fill: parent
                anchors.margins: 1
                smooth: true
                lineWidth: 1.5
                fillOpacity: 0.28
                direction: Charts.XYChart.ZeroAtEnd
                yRange { from: 0; to: 100; automatic: false }
                colorSource: Charts.SingleValueSource { value: metric.tint }
                valueSources: Charts.HistoryProxySource {
                    source: Charts.SingleValueSource { value: Math.max(0, Math.min(100, metric.value)) }
                    maximumHistory: 40
                    interval: 1500
                }
            }
        }
    }

    // ---------- task manager data ----------
    Process.ApplicationDataModel {
        id: apps
        enabledAttributes: ["appName", "iconName", "usage", "memory"]
        readonly property int nameCol: enabledAttributes.indexOf("appName")
        readonly property int iconCol: enabledAttributes.indexOf("iconName")
        readonly property int cpuCol: enabledAttributes.indexOf("usage")
        readonly property int memCol: enabledAttributes.indexOf("memory")
    }
    KItemModels.KSortFilterProxyModel {
        id: topApps
        sourceModel: apps
        sortColumn: root.sortBy === "cpu" ? apps.cpuCol : apps.memCol
        sortRoleName: "Value"
        sortOrder: Qt.DescendingOrder
    }
    Process.ProcessController {
        id: controller
        window: root.Window.window
    }
    P5Support.DataSource {
        id: launcher
        engine: "executable"
        onNewData: (source) => disconnectSource(source)
    }

    // the process model updates in place; this tick re-evaluates row bindings
    property int tick: 0
    Timer { interval: 2000; running: true; repeat: true; onTriggered: root.tick++ }

    function cell(row, col, role) {
        root.tick;  // dependency
        return topApps.data(topApps.index(row, col), role);
    }

    fullRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 17
        Layout.preferredHeight: Kirigami.Units.gridUnit * 17.5
        Layout.minimumWidth: Kirigami.Units.gridUnit * 15
        Layout.minimumHeight: Kirigami.Units.gridUnit * 16

        RectangularShadow {
            anchors.fill: glass
            offset.y: 4
            radius: glass.radius
            blur: 24
            color: Qt.rgba(0, 0, 0, 0.18)
        }

        Item {
            id: glass
            anchors.fill: parent
            anchors.margins: 6
            readonly property real radius: Kirigami.Units.gridUnit * 1.3

            LiquidGlass {
                anchors.fill: parent
                radius: glass.radius
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing * 1.2
                spacing: Kirigami.Units.smallSpacing * 1.5

                Metric {
                    label: "CPU"
                    reading: Math.round(cpu.value || 0) + "%"
                    detail: Math.round(cpuTemp.value || 0) + "°C"
                    detailColor: root.level(cpuTemp.value || 0, 75, 85)
                    value: cpu.value || 0
                    tint: root.blue
                }
                Metric {
                    label: "GPU"
                    reading: Math.round(gpu.value || 0) + "%"
                    detail: Math.round(root.gpuTempValue) + "°C"
                    detailColor: root.level(root.gpuTempValue, 75, 90)
                    value: gpu.value || 0
                    tint: root.purple
                }
                Metric {
                    label: "RAM"
                    reading: Math.round(mem.value || 0) + "%"
                    detail: root.gb(memUsed.value) + "/" + Math.round((memTotal.value || 0) / 1073741824) + " GB"
                    value: mem.value || 0
                    tint: root.level(mem.value || 0, 75, 90)
                }
                Metric {
                    label: "VRAM"
                    reading: Math.round(root.vramPercent) + "%"
                    detail: root.gb(vram.value) + "/" + Math.round((vramTotal.value || 0) / 1073741824) + " GB"
                    value: root.vramPercent
                    tint: root.teal
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    Kirigami.Icon {
                        source: "go-down-symbolic"; isMask: true; color: root.dim
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small; Layout.preferredHeight: Layout.preferredWidth
                    }
                    PC3.Label { text: root.rate(down.value); color: root.ink; font.pointSize: Kirigami.Theme.smallFont.pointSize; font.features: { "tnum": 1 } }
                    Item { Layout.preferredWidth: Kirigami.Units.largeSpacing }
                    Kirigami.Icon {
                        source: "go-up-symbolic"; isMask: true; color: root.dim
                        Layout.preferredWidth: Kirigami.Units.iconSizes.small; Layout.preferredHeight: Layout.preferredWidth
                    }
                    PC3.Label { text: root.rate(up.value); color: root.ink; font.pointSize: Kirigami.Theme.smallFont.pointSize; font.features: { "tnum": 1 } }
                    Item { Layout.fillWidth: true }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 1
                    color: Qt.rgba(1, 1, 1, 0.2)
                }

                // ---------- task manager header: sort toggle + open System Monitor ----------
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing

                    PC3.Label {
                        text: "Top apps"
                        color: root.ink
                        font.weight: Font.DemiBold
                    }
                    Item { Layout.fillWidth: true }

                    Rectangle {
                        id: segment
                        implicitWidth: segRow.implicitWidth + 4
                        implicitHeight: segRow.implicitHeight + 4
                        radius: height / 2
                        color: Qt.rgba(1, 1, 1, 0.08)
                        border.color: Qt.rgba(1, 1, 1, 0.14)

                        Row {
                            id: segRow
                            anchors.centerIn: parent
                            Repeater {
                                model: [{ key: "cpu", text: "CPU" }, { key: "memory", text: "RAM" }]
                                delegate: Rectangle {
                                    required property var modelData
                                    readonly property bool active: root.sortBy === modelData.key
                                    width: segLabel.implicitWidth + Kirigami.Units.largeSpacing * 1.6
                                    height: segLabel.implicitHeight + 4
                                    radius: height / 2
                                    color: active ? Qt.rgba(1, 1, 1, 0.22) : "transparent"
                                    Behavior on color { ColorAnimation { duration: 150 } }
                                    PC3.Label {
                                        id: segLabel
                                        anchors.centerIn: parent
                                        text: modelData.text
                                        color: active ? root.ink : root.dim
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                        font.weight: Font.DemiBold
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.sortBy = modelData.key
                                    }
                                }
                            }
                        }
                    }

                    PC3.ToolButton {
                        icon.name: "utilities-system-monitor-symbolic"
                        display: PC3.AbstractButton.IconOnly
                        implicitWidth: Kirigami.Units.iconSizes.small + Kirigami.Units.smallSpacing * 2
                        implicitHeight: implicitWidth
                        PC3.ToolTip.text: "Open System Monitor"
                        PC3.ToolTip.visible: hovered
                        onClicked: launcher.connectSource("plasma-systemmonitor")
                    }
                }

                // ---------- task manager rows ----------
                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    interactive: false
                    model: topApps
                    spacing: 1

                    delegate: Rectangle {
                        id: row
                        required property int index
                        visible: index < 5
                        width: ListView.view.width
                        height: index < 5 ? Kirigami.Units.gridUnit * 1.35 : 0
                        radius: 7
                        color: hover.hovered ? Qt.rgba(1, 1, 1, 0.1) : "transparent"

                        readonly property string name: root.cell(index, apps.nameCol, Qt.DisplayRole) || ""
                        readonly property string icon: root.cell(index, apps.iconCol, Qt.DisplayRole) || "application-x-executable"
                        readonly property string cpuText: (cpuValue / root.threads).toFixed(1) + "%"
                        readonly property string memText: root.cell(index, apps.memCol, Process.ProcessDataModel.FormattedValue) || ""
                        readonly property real cpuValue: root.cell(index, apps.cpuCol, Process.ProcessDataModel.Value) || 0

                        HoverHandler { id: hover }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: Kirigami.Units.smallSpacing
                            anchors.rightMargin: Kirigami.Units.smallSpacing
                            spacing: Kirigami.Units.smallSpacing

                            Kirigami.Icon {
                                source: row.icon
                                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                Layout.preferredHeight: Layout.preferredWidth
                            }
                            PC3.Label {
                                text: row.name
                                color: root.ink
                                elide: Text.ElideRight
                                font.pointSize: Kirigami.Theme.smallFont.pointSize * 1.05
                                Layout.fillWidth: true
                            }
                            PC3.Label {
                                text: row.cpuText
                                color: root.sortBy === "cpu" ? root.ink : root.dim
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                font.features: { "tnum": 1 }
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 2.4
                                visible: !hover.hovered
                            }
                            PC3.Label {
                                text: row.memText
                                color: root.sortBy === "memory" ? root.ink : root.dim
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                font.features: { "tnum": 1 }
                                horizontalAlignment: Text.AlignRight
                                Layout.preferredWidth: Kirigami.Units.gridUnit * 3.4
                                visible: !hover.hovered
                            }
                            // on hover: end the app
                            PC3.ToolButton {
                                visible: hover.hovered
                                icon.name: "process-stop-symbolic"
                                text: "End"
                                display: PC3.AbstractButton.TextBesideIcon
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                                implicitHeight: row.height - 2
                                onClicked: {
                                    const pids = topApps.data(topApps.index(row.index, 0), Process.ProcessDataModel.PIDs);
                                    if (pids && pids.length) {
                                        controller.sendSignal(pids, Process.Signal.TerminateSignal);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
