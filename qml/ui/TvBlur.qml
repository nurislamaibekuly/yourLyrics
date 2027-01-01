import QtQuick

// The blur behind the TV screens, as the layer effect of what is behind them: a true
// Gaussian, both ways, on a copy small enough that it costs next to nothing and wide
// enough that no shape survives. Set strength to fade it in.
Item {
    id: root

    property var source
    property real strength: 1
    // The copy is this tall. Blur widths are in its pixels, so they look the same on any screen.
    readonly property int lines: 180
    readonly property size small: Qt.size(Math.max(1, Math.round(lines * width / Math.max(1, height))), lines)

    component Pass: ShaderEffect {
        width: root.width
        height: root.height
        visible: false
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: root.small
    }

    Pass {
        id: copy
        property var source: root.source
        property vector2d cell: Qt.vector2d(1 / root.small.width, 1 / root.small.height)
        fragmentShader: "qrc:/shaders/tv_down.frag.qsb"
    }
    component Blur: Pass {
        property var source
        property vector2d step
        property real sigma: 15 * root.strength
        fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
    }
    Blur { id: across; source: copy; step: Qt.vector2d(1 / root.small.width, 0) }
    Blur { id: down; source: across; step: Qt.vector2d(0, 1 / root.small.height) }

    ShaderEffect {
        anchors.fill: parent
        property var source: root.source
        property var blurred: down
        property real strength: root.strength
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/tv_material.frag.qsb"
    }
}
