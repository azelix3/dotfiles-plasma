import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import org.kde.notificationmanager as NotificationManager

PlasmoidItem {
    id: root

    preferredRepresentation: compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    property date now: new Date()

    Timer {
        // tick on the second boundary so the minute flips exactly on time
        interval: 1000 - (new Date()).getMilliseconds()
        running: true
        repeat: true
        onTriggered: {
            root.now = new Date();
            interval = 1000 - root.now.getMilliseconds();
        }
    }

    function timeAgo(d) {
        const secs = Math.floor((now - d) / 1000);
        if (secs < 60) return "now";
        if (secs < 3600) return Math.floor(secs / 60) + "m ago";
        if (secs < 86400) return Math.floor(secs / 3600) + "h ago";
        return Qt.formatDate(d, "MMM d");
    }

    NotificationManager.Settings { id: notificationSettings }

    NotificationManager.Notifications {
        id: notifications
        showExpired: true
        showDismissed: true
        showJobs: false
        sortMode: NotificationManager.Notifications.SortByDate
        groupMode: NotificationManager.Notifications.GroupDisabled
        blacklistedDesktopEntries: notificationSettings.historyBlacklistedApplications
    }

    // "Fri Oct 24 07:28"
    compactRepresentation: Item {
        id: button
        Layout.fillHeight: true
        Layout.minimumWidth: label.implicitWidth + Kirigami.Units.largeSpacing * 2
        Layout.preferredWidth: Layout.minimumWidth

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: parent.height - 6
            radius: height / 2
            color: Kirigami.Theme.textColor
            opacity: root.expanded ? 0.28 : 0
        }

        PC3.Label {
            id: label
            anchors.centerIn: parent
            text: Qt.formatDateTime(root.now, "ddd MMM d") + " " + Qt.formatTime(root.now, "HH:mm")
            font.features: { "tnum": 1 }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.expanded = !root.expanded
        }
    }

    // Notification Center: notifications only
    fullRepresentation: ColumnLayout {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 22
        Layout.minimumWidth: Kirigami.Units.gridUnit * 22
        Layout.preferredHeight: Kirigami.Units.gridUnit * 24
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            Layout.fillWidth: true
            PC3.Label {
                Layout.fillWidth: true
                text: "Notifications"
                font.weight: Font.Bold
                font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.2
            }
            PC3.ToolButton {
                visible: notifications.count > 0
                text: "Clear All"
                onClicked: notifications.clear(NotificationManager.Notifications.ClearExpired)
            }
        }

        PC3.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ListView {
                id: list
                model: notifications
                spacing: Kirigami.Units.smallSpacing * 2
                clip: true

                PC3.Label {
                    anchors.centerIn: parent
                    visible: list.count === 0
                    text: "No Notifications"
                    opacity: 0.5
                }

                delegate: Rectangle {
                    id: card
                    required property int index
                    required property var model
                    width: ListView.view.width
                    implicitHeight: row.implicitHeight + Kirigami.Units.largeSpacing * 2
                    radius: Kirigami.Units.gridUnit * 0.9
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.07)
                    border.width: 1
                    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)

                    HoverHandler { id: cardHover }

                    RowLayout {
                        id: row
                        anchors.fill: parent
                        anchors.margins: Kirigami.Units.largeSpacing
                        spacing: Kirigami.Units.largeSpacing

                        Kirigami.Icon {
                            Layout.alignment: Qt.AlignTop
                            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                            Layout.preferredHeight: Layout.preferredWidth
                            source: card.model.applicationIconName || card.model.iconName || "preferences-desktop-notification"
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            RowLayout {
                                Layout.fillWidth: true
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: card.model.summary || card.model.applicationName || ""
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                PC3.Label {
                                    text: card.model.created ? root.timeAgo(card.model.created) : ""
                                    font: Kirigami.Theme.smallFont
                                    opacity: 0.5
                                }
                            }
                            PC3.Label {
                                Layout.fillWidth: true
                                visible: text !== ""
                                text: card.model.body || ""
                                textFormat: Text.StyledText
                                wrapMode: Text.Wrap
                                maximumLineCount: 4
                                elide: Text.ElideRight
                                opacity: 0.85
                            }
                        }
                    }

                    PC3.ToolButton {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.margins: -Kirigami.Units.smallSpacing
                        visible: cardHover.hovered
                        icon.name: "window-close-symbolic"
                        display: PC3.AbstractButton.IconOnly
                        width: Kirigami.Units.gridUnit * 1.2
                        height: width
                        onClicked: notifications.close(notifications.index(card.index, 0))
                    }
                }
            }
        }
    }
}
