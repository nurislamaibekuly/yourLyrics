import QtQuick
import QtQuick.Window

// Small label with a band of light sweeping across it, ported from yourMusic's
// CenterGlowBadgeText ("Sing" under the progress bar).
Item {
    id: root

    property string text: ""
    property string fontFamily: ""
    property real fontSize: 12
    property real base: 0.4
    property bool shown: true
    readonly property real pad: Math.ceil(fontSize)

    width: label.implicitWidth
    height: label.implicitHeight
    visible: opacity > 0.001

    ShaderEffect {
        id: sweep
        x: -root.pad
        y: -root.pad
        width: root.width + root.pad * 2
        height: root.height + root.pad * 2
        property var source: ShaderEffectSource {
            sourceItem: glyphs
            hideSource: true
            smooth: true
            textureSize: Qt.size(Math.max(1, Math.ceil(sweep.width * Screen.devicePixelRatio * appSettings.uiScale)),
                                 Math.max(1, Math.ceil(sweep.height * Screen.devicePixelRatio * appSettings.uiScale)))
        }
        property vector2d size: Qt.vector2d(width, height)
        property real pad: root.pad
        property real base: root.base
        property real glow: root.fontSize * 0.36
        property real phase: -0.6
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/glow_sweep.frag.qsb"

        NumberAnimation on phase {
            running: root.shown && root.visible
            loops: Animation.Infinite
            from: -0.6
            to: 1.6
            duration: 3800
            easing.type: Easing.InOutQuad
        }
    }

    Item {
        id: glyphs
        x: -root.pad
        y: -root.pad
        width: sweep.width
        height: sweep.height

        Text {
            id: label
            x: root.pad
            y: root.pad
            text: root.text
            color: "#ffffff"
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            font.weight: Font.DemiBold
        }
    }
}
