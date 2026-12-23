import QtQuick
import QtQuick.Window

// Progressive blur for the immersive (bleed) artwork. The art stays sharp over
// most of the panel and blurs smoothly near the bottom and right edges, where
// it fades into the backdrop. One shader pass samples mip levels, so the blur
// has no visible steps between strengths.
Item {
    id: root

    required property Item sourceItem
    // Mipmapped copy of the art, shared with the glow behind it.
    readonly property alias texture: snapshot
    property real strength: 1
    property real radiusMin: 0
    property real radiusMax: 55
    property real rampStart: 0.56
    property real rampEnd: 0.98
    property real rampStartX: 0.54
    property real rampEndX: 1.0
    property real rampX: 0
    property real dim: 0

    // Cap the snapshot so mipmaps stay cheap; the blur hides the lost detail.
    readonly property size snapshotSize: {
        const density = Screen.devicePixelRatio * appSettings.uiScale
        const pixels = Math.max(1, Math.min(1440, Math.round(root.width * density)))
        return Qt.size(pixels, Math.max(1, Math.min(2048,
            Math.round(pixels * root.height / Math.max(1, root.width)))))
    }

    ShaderEffectSource {
        id: snapshot
        sourceItem: root.sourceItem
        // Only take over drawing while the blur is shown; otherwise the source
        // stays visible on its own.
        hideSource: root.visible
        visible: false
        live: true
        smooth: true
        mipmap: true
        textureSize: root.snapshotSize
    }

    ShaderEffect {
        anchors.fill: parent
        property var source: snapshot
        property vector2d size: Qt.vector2d(Math.max(1, root.width), Math.max(1, root.height))
        property vector2d texel: Qt.vector2d(
            1.0 / Math.max(1, snapshot.textureSize.width),
            1.0 / Math.max(1, snapshot.textureSize.height))
        property real strength: root.strength
        property real radiusMin: root.radiusMin
        property real radiusMax: root.radiusMax
        property real rampStart: root.rampStart
        property real rampEnd: root.rampEnd
        property real rampStartX: root.rampStartX
        property real rampEndX: root.rampEndX
        property real rampX: root.rampX
        property real dim: root.dim
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/immersive_artwork.frag.qsb"
    }
}
