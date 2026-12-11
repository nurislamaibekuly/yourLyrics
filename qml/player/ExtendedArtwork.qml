import QtQuick

// Composition and progressive blur for extended artwork: preserve the decoded
// frame, reflect its lower
// extension, then blur the shared composition with the same curved ramp.
Item {
    id: root
    required property Item sourceItem
    property real frameAspect: 1
    property bool wide: false
    property bool live: true
    property real compositionMix: 1

    ShaderEffectSource {
        id: frameTexture
        sourceItem: root.sourceItem
        hideSource: true
        visible: false
        live: root.live
        mipmap: true
        smooth: true
        textureSize: Qt.size(Math.max(1, Math.min(1024, root.sourceItem.width * Screen.devicePixelRatio * appSettings.uiScale)),
                             Math.max(1, Math.min(2048, root.sourceItem.height * Screen.devicePixelRatio * appSettings.uiScale)))
    }

    ShaderEffect {
        anchors.fill: parent
        property var frame: frameTexture
        property vector2d viewportSize: Qt.vector2d(Math.max(1, root.width), Math.max(1, root.height))
        property vector2d frameSize: Qt.vector2d(frameTexture.textureSize.width, frameTexture.textureSize.height)
        property real frameAspect: root.frameAspect
        property real wideMode: root.wide ? 1 : 0
        property real compositionMix: root.compositionMix
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/extended_artwork.frag.qsb"
    }
}
