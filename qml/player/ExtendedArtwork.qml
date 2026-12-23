import QtQuick

// Composition and progressive blur for extended artwork: preserve the decoded
// frame, reflect its lower
// extension, then blur the shared composition with the same curved ramp.
Item {
    id: root
    // Either an item to capture, or a mipmapped texture of the frame.
    property Item sourceItem: null
    property ShaderEffectSource texture: null
    property real frameAspect: 1
    property bool wide: false
    property bool live: true
    property real compositionMix: 1
    // Puts the whole picture out of focus, 0..1 (wide mode).
    property real soften: 0
    // 0: mirrored copies beside the square. 1: the square itself, widened to the window.
    property real widen: 0
    // Where the sharp square sits in wide mode: full height and centred by default.
    property real artSize: Math.min(width, height)
    property real artLeft: (width - artSize) / 2
    property real artTop: 0

    ShaderEffectSource {
        id: frameTexture
        sourceItem: root.sourceItem
        hideSource: true
        visible: false
        live: root.live
        mipmap: true
        smooth: true
        textureSize: !root.sourceItem ? Qt.size(1, 1)
            : Qt.size(Math.max(1, Math.min(1024, root.sourceItem.width * Screen.devicePixelRatio * appSettings.uiScale)),
                      Math.max(1, Math.min(2048, root.sourceItem.height * Screen.devicePixelRatio * appSettings.uiScale)))
    }

    ShaderEffect {
        anchors.fill: parent
        property ShaderEffectSource frame: root.texture || frameTexture
        property vector2d viewportSize: Qt.vector2d(Math.max(1, root.width), Math.max(1, root.height))
        property vector2d frameSize: Qt.vector2d(frame.textureSize.width, frame.textureSize.height)
        property real frameAspect: root.frameAspect
        property real wideMode: root.wide ? 1 : 0
        property real compositionMix: root.compositionMix
        property real artLeft: root.artLeft
        property real artTop: root.artTop
        property real artSize: Math.max(1, root.artSize)
        property real soften: root.soften
        property real widen: root.widen
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/extended_artwork.frag.qsb"
    }
}
