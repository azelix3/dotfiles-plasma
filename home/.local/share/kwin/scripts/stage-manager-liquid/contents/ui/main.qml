import QtQuick

// Thin loader. KWin's QML engine caches a component by URL for the whole session, so the
// stage manager is created from a fresh URL each start and edits apply on a script reload.
// It's created without a parent: a Window nested under an Item waits for that Item's window,
// and this shell has none, so the strip would never show.
Item {
    property var stage: null

    Component.onCompleted: {
        const c = Qt.createComponent(Qt.resolvedUrl("StageManager.qml") + "?v=" + Date.now());
        if (c.status === Component.Ready)
            stage = c.createObject(null);
        else
            console.warn("stage manager failed to load:", c.errorString());
    }
    Component.onDestruction: if (stage) stage.destroy()
}
