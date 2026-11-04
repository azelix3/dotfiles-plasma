import QtQuick
import QtQuick.Effects
import org.kde.plasma.plasmoid

// Apple-style liquid glass backdrop: the wallpaper behind the widget, blurred, made more vivid,
// and refracted through a bevelled rim. Falls back to a plain frosted fill if the wallpaper
// can't be reached (e.g. the widget is on a panel).
Item {
    id: glass

    property real radius: 24
    property real bevel: 22
    property real refraction: 18
    property real dispersion: 0.06
    property real tint: 0.12
    property real saturation: 1.4
    property real brightness: 1.02
    property real rim: 0.9
    property real blur: 1.0

    readonly property Item wallpaper: {
        const c = Plasmoid.containment;
        return c && c.wallpaperGraphicsObject instanceof Item ? c.wallpaperGraphicsObject : null;
    }

    // where this widget sits on the wallpaper; widgets can be dragged, so keep it fresh
    property rect area: Qt.rect(0, 0, 1, 1)
    function updateArea() {
        if (!wallpaper || wallpaper.width <= 0 || wallpaper.height <= 0) {
            return;
        }
        const pos = glass.mapToItem(wallpaper, 0, 0);
        const next = Qt.rect(pos.x / wallpaper.width, pos.y / wallpaper.height,
                             width / wallpaper.width, height / wallpaper.height);
        if (next.x !== area.x || next.y !== area.y || next.width !== area.width || next.height !== area.height) {
            area = next;
        }
    }
    onWidthChanged: updateArea()
    onHeightChanged: updateArea()
    onWallpaperChanged: updateArea()
    Timer {
        interval: 250
        running: glass.wallpaper !== null && glass.visible
        repeat: true
        onTriggered: glass.updateArea()
    }

    // the whole wallpaper, blurred once and reused; it only re-renders when the wallpaper changes
    ShaderEffectSource {
        id: wallpaperTexture
        sourceItem: glass.wallpaper
        hideSource: false
        visible: false
    }
    MultiEffect {
        id: blurred
        source: wallpaperTexture
        width: glass.wallpaper ? glass.wallpaper.width : 0
        height: glass.wallpaper ? glass.wallpaper.height : 0
        blurEnabled: true
        blurMax: 64
        blur: glass.blur
        autoPaddingEnabled: false
        // stays "visible" so it keeps rendering; blurredTexture hides it from view
        visible: glass.wallpaper !== null
    }
    ShaderEffectSource {
        id: blurredTexture
        sourceItem: glass.wallpaper ? blurred : null
        hideSource: true
        visible: false
    }

    ShaderEffect {
        anchors.fill: parent
        visible: glass.wallpaper !== null
        property variant source: blurredTexture
        property size size: Qt.size(width, height)
        property rect srcRect: glass.area
        property real radius: glass.radius
        property real bevel: glass.bevel
        property real refraction: glass.refraction
        property real dispersion: glass.dispersion
        property real tint: glass.tint
        property real saturation: glass.saturation
        property real brightness: glass.brightness
        property real rim: glass.rim
        fragmentShader: Qt.resolvedUrl("glass.frag.qsb")
    }

    Rectangle {
        anchors.fill: parent
        visible: glass.wallpaper === null
        radius: glass.radius
        color: Qt.rgba(1, 1, 1, 0.3)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.65)
    }
}
