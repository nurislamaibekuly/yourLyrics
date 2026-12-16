import QtQuick

// Draws sourceItem with a blur that grows towards the bottom. Each level blurs
// the one before it at a lower resolution, using the sheet header's Gaussian.
Item {
    id: root

    required property Item sourceItem
    property real strength: 1
    property real rampStart: 0.42
    property real rampEnd: 0.86
    property real dim: 0.28
    property real dimEnd: 1

    component Pass: ShaderEffect {
        property var source
        property vector2d step
        property real sigma
        property size size
        width: root.width
        height: root.height
        visible: false
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: size
    }

    component Level: Item {
        id: level
        property var input
        property int pixels
        property real sigma
        readonly property alias output: vertical
        readonly property size size: Qt.size(pixels,
            Math.max(1, Math.round(pixels * root.height / Math.max(1, root.width))))
        Pass {
            id: horizontal
            source: level.input
            step: Qt.vector2d(1 / level.size.width, 0)
            sigma: level.sigma
            size: level.size
        }
        Pass {
            id: vertical
            source: horizontal
            step: Qt.vector2d(0, 1 / level.size.height)
            sigma: level.sigma
            size: level.size
        }
    }

    ShaderEffectSource {
        id: sharp
        sourceItem: root.sourceItem
        hideSource: true
        visible: false
        smooth: true
        mipmap: true
    }

    Level { id: light; input: sharp; pixels: 340; sigma: 1.5 }
    Level { id: medium; input: light.output; pixels: 170; sigma: 2.5 }
    Level { id: heavy; input: medium.output; pixels: 85; sigma: 3 }

    ShaderEffect {
        anchors.fill: parent
        property var level0: sharp
        property var level1: light.output
        property var level2: medium.output
        property var level3: heavy.output
        property real strength: root.strength
        property real rampStart: root.rampStart
        property real rampEnd: root.rampEnd
        property real dim: root.dim
        property real dimEnd: root.dimEnd
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/mini_blur.frag.qsb"
    }
}
