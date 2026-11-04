import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    toolTipMainText: ""
    toolTipSubText: ""

    readonly property color claudeOrange: "#D97757"
    readonly property color ink: "#1d1d1f"
    // text drawn straight on the glass, white like macOS widgets
    readonly property color glassInk: "white"
    readonly property string claudeBin: "$HOME/.local/bin/claude"
    property bool busy: false
    property string pending: ""
    // conversation is kept across questions until cleared, so follow-ups have context
    property string sessionId: ""

    // kind: "user" | "assistant" | "error" | "permission"
    // for permission rows, detail holds the denials as JSON and status is pending/allowed/denied
    ListModel { id: chat }

    function b64(s) { return Qt.btoa(unescape(encodeURIComponent(s))); }

    P5Support.DataSource {
        id: exec
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            if (source !== root.pending) return;
            root.busy = false;
            root.handleResult((data["stdout"] || "").trim(), (data["stderr"] || "").trim());
        }
    }

    function handleResult(out, err) {
        // the json result is the last line; anything before it is noise
        const lines = out.split("\n");
        let res = null;
        for (let i = lines.length - 1; i >= 0 && !res; i--) {
            try { res = JSON.parse(lines[i]); } catch (e) {}
        }
        if (!res) {
            chat.append({ kind: "error", text: err || out || "No answer.", detail: "", status: "" });
            return;
        }
        if (res.session_id) sessionId = res.session_id;
        if (res.result)
            chat.append({ kind: res.is_error ? "error" : "assistant", text: res.result, detail: "", status: "" });
        const denials = res.permission_denials || [];
        if (denials.length)
            chat.append({ kind: "permission", text: "", detail: JSON.stringify(denials), status: "pending" });
    }

    function run(prompt, rules) {
        busy = true;
        let cmd = "cd \"$HOME\" && echo " + b64(prompt) + " | base64 -d | " + claudeBin +
                  " -p --output-format json --permission-prompts none";
        if (/^[0-9a-f-]{36}$/.test(sessionId)) cmd += " --resume " + sessionId;
        if (rules.length) {
            cmd += " --allowedTools";
            // base64 keeps rules (which contain spaces, quotes, parens) out of shell parsing
            for (const r of rules) cmd += " \"$(echo " + b64(r) + " | base64 -d)\"";
        }
        // the timestamp makes each source unique
        pending = cmd + " # " + Date.now();
        exec.connectSource(pending);
    }

    function ask(q) {
        q = q.trim();
        if (!q || busy) return;
        // asking something new implicitly declines any open request
        for (let i = 0; i < chat.count; i++)
            if (chat.get(i).status === "pending") chat.setProperty(i, "status", "denied");
        chat.append({ kind: "user", text: q, detail: "", status: "" });
        run(q, []);
    }

    function describe(d) {
        const i = d.tool_input || {};
        if (i.command) return i.command;
        if (i.file_path) return i.file_path;
        if (i.url) return i.url;
        return JSON.stringify(i);
    }

    // exact: allow just these calls; otherwise allow each tool outright for the follow-up turn
    function approve(index, exact) {
        if (busy) return;
        const denials = JSON.parse(chat.get(index).detail);
        const rules = [];
        const what = [];
        for (const d of denials) {
            const cmd = d.tool_input && d.tool_input.command;
            const rule = exact && d.tool_name === "Bash" && cmd ? "Bash(" + cmd + ")" : d.tool_name;
            if (rules.indexOf(rule) < 0) rules.push(rule);
            what.push(d.tool_name + ": " + describe(d));
        }
        chat.setProperty(index, "status", "allowed");
        run("I approved the following, go ahead and run it now:\n" + what.join("\n"), rules);
    }

    function deny(index) {
        chat.setProperty(index, "status", "denied");
    }

    function reset() {
        if (busy) return;
        chat.clear();
        sessionId = "";
    }

    fullRepresentation: Item {
        id: full

        readonly property real compactHeight: Kirigami.Units.gridUnit * 6.5
        readonly property real maxChatHeight: Kirigami.Units.gridUnit * 22
        readonly property bool expanded: chat.count > 0 || root.busy
        // glass margins + header + input + spacing, plus the conversation when there is one
        readonly property real targetHeight: expanded
            ? compactHeight + Kirigami.Units.largeSpacing + Math.min(maxChatHeight, Math.max(Kirigami.Units.gridUnit * 2, messages.implicitHeight))
            : compactHeight

        Layout.preferredWidth: Kirigami.Units.gridUnit * 17
        Layout.minimumWidth: Kirigami.Units.gridUnit * 15
        // the desktop container grows to the minimum, so drive it from the content
        Layout.preferredHeight: targetHeight
        Layout.minimumHeight: targetHeight

        // soft drop shadow
        RectangularShadow {
            anchors.fill: glass
            offset.y: 4
            radius: glass.radius
            blur: 24
            color: Qt.rgba(0, 0, 0, 0.18)
        }

        // liquid glass body: real blurred, refracted wallpaper (see LiquidGlass.qml)
        // sized from the content rather than filling, so it shrinks back even if the container keeps its size
        Item {
            id: glass
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            height: full.targetHeight - 12
            Behavior on height { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
            readonly property real radius: Kirigami.Units.gridUnit * 1.6
            clip: true

            LiquidGlass {
                anchors.fill: parent
                radius: glass.radius
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing * 1.5
                spacing: Kirigami.Units.largeSpacing

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing * 2

                    // the Claude spark itself, not the ✳ glyph the emoji font redraws
                    Image {
                        source: Qt.resolvedUrl("../images/claude.svg")
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 1.2
                        Layout.preferredHeight: Kirigami.Units.gridUnit * 1.2
                        sourceSize: Qt.size(Kirigami.Units.gridUnit * 2.4, Kirigami.Units.gridUnit * 2.4)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                    PC3.Label {
                        Layout.fillWidth: true
                        text: "Ask Claude"
                        color: root.glassInk
                        font.weight: Font.DemiBold
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 1.1
                    }
                    // thinking indicator
                    Row {
                        visible: root.busy
                        spacing: 6
                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                width: 7; height: 7; radius: 3.5
                                color: root.claudeOrange
                                SequentialAnimation on opacity {
                                    running: root.busy
                                    loops: Animation.Infinite
                                    PauseAnimation { duration: index * 150 }
                                    NumberAnimation { from: 0.25; to: 1; duration: 350 }
                                    NumberAnimation { from: 1; to: 0.25; duration: 350 }
                                    PauseAnimation { duration: (2 - index) * 150 }
                                }
                            }
                        }
                    }

                    PC3.ToolButton {
                        visible: chat.count > 0 && !root.busy
                        icon.name: "edit-clear-symbolic"
                        onClicked: { root.reset(); input.text = ""; input.forceActiveFocus(); }
                        PC3.ToolTip.text: "New conversation"
                        PC3.ToolTip.visible: hovered
                    }
                }

                // pill-shaped input
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 2.2
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, input.activeFocus ? 0.32 : 0.20)
                    border.width: 1
                    border.color: input.activeFocus ? Qt.alpha(root.claudeOrange, 0.8) : Qt.rgba(1, 1, 1, 0.45)
                    Behavior on color { ColorAnimation { duration: 150 } }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.largeSpacing
                        anchors.rightMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing

                        QQC2.TextField {
                            id: input
                            Layout.fillWidth: true
                            placeholderText: chat.count > 0 ? "Reply…" : "What's on your mind?"
                            placeholderTextColor: Qt.rgba(1, 1, 1, 0.7)
                            color: root.glassInk
                            background: null
                            enabled: !root.busy
                            onAccepted: { root.ask(text); text = ""; }
                            Keys.onEscapePressed: { text = ""; root.reset(); }
                        }

                        Rectangle {
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 1.7
                            Layout.preferredHeight: width
                            radius: width / 2
                            color: root.claudeOrange
                            opacity: input.text.trim() && !root.busy ? 1 : 0.35
                            Kirigami.Icon {
                                anchors.centerIn: parent
                                width: parent.width * 0.6
                                height: width
                                source: "go-up-symbolic"
                                isMask: true
                                color: "white"
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: { root.ask(input.text); input.text = ""; }
                            }
                        }
                    }
                }

                // conversation, inside the glass
                Flickable {
                    id: scroller
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    visible: full.expanded
                    clip: true
                    contentWidth: width
                    contentHeight: messages.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    QQC2.ScrollBar.vertical: PC3.ScrollBar { id: chatBar; policy: scroller.contentHeight > scroller.height ? QQC2.ScrollBar.AsNeeded : QQC2.ScrollBar.AlwaysOff }
                    // follow the newest message
                    onContentHeightChanged: contentY = Math.max(0, contentHeight - height)

                    Column {
                        id: messages
                        // leave a lane for the scrollbar so it never covers the text
                        width: scroller.width - chatBar.width - Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.largeSpacing

                        Repeater {
                            model: chat
                            delegate: Loader {
                                required property int index
                                required property string kind
                                required property string text
                                required property string detail
                                required property string status
                                width: messages.width
                                sourceComponent: kind === "permission" ? permissionCard
                                               : kind === "user" ? userBubble : replyText
                            }
                        }

                        PC3.Label {
                            visible: root.busy
                            text: "Thinking…"
                            color: Qt.rgba(1, 1, 1, 0.75)
                            font.italic: true
                        }
                    }
                }
            }
        }

        Component {
            id: userBubble
            Item {
                implicitHeight: bubble.height
                Rectangle {
                    id: bubble
                    anchors.right: parent.right
                    width: Math.min(parent.width * 0.85, userLabel.implicitWidth + Kirigami.Units.largeSpacing * 2)
                    height: userLabel.implicitHeight + Kirigami.Units.smallSpacing * 3
                    radius: Kirigami.Units.gridUnit * 0.8
                    color: Qt.alpha(root.claudeOrange, 0.35)
                    border.width: 1
                    border.color: Qt.alpha(root.claudeOrange, 0.55)
                    QQC2.Label {
                        id: userLabel
                        anchors.centerIn: parent
                        width: parent.width - Kirigami.Units.largeSpacing * 2
                        text: parent.parent.parent.text
                        color: root.glassInk
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        Component {
            id: replyText
            QQC2.TextArea {
                readonly property bool isError: parent.kind === "error"
                text: parent.text
                textFormat: isError ? TextEdit.PlainText : TextEdit.MarkdownText
                color: isError ? "#ffb4ab" : root.glassInk
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                padding: 0
                background: null
                onLinkActivated: link => Qt.openUrlExternally(link)
            }
        }

        Component {
            id: permissionCard
            Rectangle {
                readonly property int row: parent.index
                readonly property string cardState: parent.status
                readonly property var denials: JSON.parse(parent.detail)
                implicitHeight: card.implicitHeight + Kirigami.Units.largeSpacing * 2
                radius: Kirigami.Units.gridUnit * 0.8
                color: Qt.rgba(1, 1, 1, 0.55)
                border.width: 1
                border.color: cardState === "pending" ? Qt.alpha(root.claudeOrange, 0.6) : Qt.rgba(0, 0, 0, 0.12)

                ColumnLayout {
                    id: card
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: Kirigami.Units.largeSpacing }
                    spacing: Kirigami.Units.smallSpacing

                    QQC2.Label {
                        text: "Claude wants to use"
                        color: root.ink
                        font.weight: Font.DemiBold
                    }

                    Repeater {
                        model: denials
                        delegate: ColumnLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 2
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: modelData.tool_name + (modelData.tool_input && modelData.tool_input.description
                                                             ? " — " + modelData.tool_input.description : "")
                                color: Qt.rgba(0, 0, 0, 0.6)
                                wrapMode: Text.Wrap
                                font.pointSize: Kirigami.Theme.smallFont.pointSize
                            }
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: code.implicitHeight + Kirigami.Units.smallSpacing * 2
                                radius: 6
                                color: Qt.rgba(0, 0, 0, 0.06)
                                QQC2.TextArea {
                                    id: code
                                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                    text: root.describe(modelData)
                                    font.family: "monospace"
                                    color: root.ink
                                    readOnly: true
                                    selectByMouse: true
                                    wrapMode: TextEdit.WrapAnywhere
                                    padding: Kirigami.Units.smallSpacing
                                    background: null
                                }
                            }
                        }
                    }

                    RowLayout {
                        visible: cardState === "pending"
                        Layout.topMargin: Kirigami.Units.smallSpacing
                        spacing: Kirigami.Units.smallSpacing
                        PC3.Button {
                            text: "Allow"
                            icon.name: "dialog-ok-apply-symbolic"
                            enabled: !root.busy
                            onClicked: root.approve(row, true)
                            PC3.ToolTip.text: "Allow exactly this"
                            PC3.ToolTip.visible: hovered
                        }
                        PC3.Button {
                            text: "Allow tool"
                            enabled: !root.busy
                            onClicked: root.approve(row, false)
                            PC3.ToolTip.text: "Allow these tools for Claude's next reply (needed for commands with pipes or redirects)"
                            PC3.ToolTip.visible: hovered
                        }
                        Item { Layout.fillWidth: true }
                        PC3.Button {
                            text: "Deny"
                            flat: true
                            enabled: !root.busy
                            onClicked: root.deny(row)
                        }
                    }

                    QQC2.Label {
                        visible: cardState !== "pending"
                        text: cardState === "allowed" ? "✓ Allowed" : "✕ Denied"
                        color: cardState === "allowed" ? "#2e7d32" : Qt.rgba(0, 0, 0, 0.5)
                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                    }
                }
            }
        }
    }
}
