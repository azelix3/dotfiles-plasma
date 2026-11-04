import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Pdf
import QtMultimedia
import Qt.labs.folderlistmodel

Window {
    id: win

    readonly property var args: {
        const a = Qt.application.arguments
        const i = a.indexOf("--")
        return i >= 0 ? a.slice(i + 1) : []
    }
    readonly property string path: args[0] || ""
    readonly property string kind: args[1] || "info"
    readonly property string mime: args[2] || ""
    readonly property string textFile: args[3] || ""
    readonly property string sizeText: args[4] || ""
    readonly property string modified: args[5] || ""
    readonly property url fileUrl: "file://" + path.split("/").map(encodeURIComponent).join("/")
    readonly property string fileName: path.substring(path.lastIndexOf("/") + 1)

    width: Math.round(Screen.width * (kind === "info" || kind === "audio" ? 0.3 : 0.6))
    height: Math.round(Screen.height * (kind === "info" || kind === "audio" ? 0.3 : 0.7))
    minimumWidth: 360
    minimumHeight: 220
    visible: true
    title: "Quick Look — " + fileName
    flags: Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
    color: "transparent"

    Shortcut { sequences: ["Space", "Escape", "Q"]; onActivated: Qt.quit() }
    Shortcut { sequence: "Return"; onActivated: { Qt.openUrlExternally(win.fileUrl); Qt.quit() } }

    Rectangle {
        anchors.fill: parent
        radius: 16
        color: "#f01b1b22"
        border.color: "#33ffffff"
        clip: true

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            // Title bar: drag to move, double-click opens the file
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 28
                MouseArea {
                    anchors.fill: parent
                    onPressed: win.startSystemMove()
                    onDoubleClicked: { Qt.openUrlExternally(win.fileUrl); Qt.quit() }
                }
                Text {
                    anchors.fill: parent
                    text: win.fileName
                    color: "white"
                    font.pixelSize: 15
                    font.bold: true
                    elide: Text.ElideMiddle
                    verticalAlignment: Text.AlignVCenter
                    rightPadding: 160
                }
                Text {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: win.sizeText + "  ·  " + win.modified
                    color: "#aaffffff"
                    font.pixelSize: 12
                }
            }

            Loader {
                Layout.fillWidth: true
                Layout.fillHeight: true
                sourceComponent: ({
                    image: imageView, video: mediaView, audio: mediaView,
                    pdf: pdfView, text: textView, folder: folderView
                })[win.kind] || infoView
            }

            Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: "Space / Esc to close  ·  Enter to open"
                color: "#66ffffff"
                font.pixelSize: 11
            }
        }
    }

    Component {
        id: imageView
        AnimatedImage {
            source: win.fileUrl
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
            onStatusChanged: if (status === Image.Error) parent.sourceComponent = infoView
        }
    }

    Component {
        id: mediaView
        Item {
            MediaPlayer {
                id: player
                source: win.fileUrl
                videoOutput: video
                audioOutput: AudioOutput {}
                Component.onCompleted: play()
            }
            VideoOutput { id: video; anchors.fill: parent; visible: win.kind === "video" }
            Text {
                anchors.centerIn: parent
                visible: win.kind === "audio"
                text: "♪"
                color: "white"
                font.pixelSize: 72
            }
            MouseArea {
                anchors.fill: parent
                onClicked: player.playbackState === MediaPlayer.PlayingState ? player.pause() : player.play()
            }
            Slider {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                from: 0
                to: Math.max(1, player.duration)
                value: player.position
                onMoved: player.position = value
            }
        }
    }

    Component {
        id: pdfView
        PdfMultiPageView {
            document: PdfDocument { source: win.fileUrl }
        }
    }

    Component {
        id: textView
        ScrollView {
            TextArea {
                id: area
                readOnly: true
                wrapMode: TextEdit.NoWrap
                color: "#eeeeee"
                font.family: "monospace"
                font.pixelSize: 13
                background: null
                Component.onCompleted: {
                    const xhr = new XMLHttpRequest()
                    xhr.open("GET", "file://" + win.textFile, false)
                    xhr.send()
                    text = xhr.responseText
                }
            }
        }
    }

    Component {
        id: folderView
        ListView {
            clip: true
            model: FolderListModel {
                folder: win.fileUrl
                showDirsFirst: true
                showHidden: false
            }
            delegate: Text {
                required property string fileName
                required property bool fileIsDir
                required property var fileSize
                width: ListView.view.width
                text: (fileIsDir ? "📁  " : "📄  ") + fileName
                color: "white"
                font.pixelSize: 14
                padding: 3
                elide: Text.ElideRight
            }
        }
    }

    Component {
        id: infoView
        Column {
            spacing: 6
            Item { width: 1; height: 20 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: "📄"; font.pixelSize: 56 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: win.mime; color: "#ccffffff"; font.pixelSize: 13 }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: win.sizeText; color: "#ccffffff"; font.pixelSize: 13 }
        }
    }
}
