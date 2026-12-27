import QtQuick
import QtQuick.Window

// Text that blends with what is behind it whenever it is see-through (under 0.85).
// Use it instead of Text for anything dimmed.
Text {
    id: root
    readonly property bool faded: opacity * color.a < 0.85
    readonly property real density: Screen.devicePixelRatio
        * (typeof appSettings !== "undefined" ? appSettings.uiScale : 1) // the installer has no settings
    layer.enabled: faded && visible && width >= 1 && height >= 1
    layer.smooth: true
    layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * density)), Math.max(1, Math.ceil(height * density)))
    layer.effect: BlendEffect {}
}
