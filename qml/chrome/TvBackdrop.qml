pragma ComponentBehavior: Bound
import QtQuick

// The tvOS Now Playing backdrop, ported from amlbg (tvos style): four spinning covers,
// one heavy blur and a fixed warp. Backdrop.qml feeds it the covers and the clock.
Item {
    id: root
    required property var artwork
    required property var prevArtwork
    required property real crossfade
    required property real time
    required property var pulse
    required property bool controlsShown
    // Where the warped mesh can't run (OpenGL ES 2.0).
    required property bool flat
    required property url mesh

    readonly property real side: 256
    // How far the covers have turned. The app plays at half speed.
    readonly property real turn: 2 * Math.PI * time * 0.5
    readonly property int layerFormat: GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.majorVersion < 3
        ? ShaderEffectSource.RGBA8 : ShaderEffectSource.RGBA16F

    // The bass and mids, eased the way the app eases them (0.4 and 0.2 a frame at 30).
    property real bass: 0
    property real mids: 0
    property real lastTime: 0
    onTimeChanged: {
        const frames = Math.max(0, time - lastTime) * 30
        lastTime = time
        bass += ((pulse.low || 0) - bass) * (1 - Math.pow(0.6, frames))
        mids += ((pulse.mid || 0) - mids) * (1 - Math.pow(0.8, frames))
    }

    property real shade: controlsShown ? 1 : 0
    Behavior on shade { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }

    Image { id: meshImage; visible: false; source: root.mesh; smooth: false }

    ShaderEffect {
        id: layers
        width: root.side; height: root.side
        visible: false
        blending: false
        property var artwork: root.artwork
        property var prevArtwork: root.prevArtwork
        property real turn: root.turn
        property real aspect: root.width / Math.max(1, root.height)
        property real bass: root.bass * root.bass
        property real mids: root.mids * root.mids
        property real crossfade: root.crossfade
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_tvos_layers.frag.qsb"
        layer.enabled: true
        layer.format: root.layerFormat
        layer.smooth: true
        layer.textureSize: Qt.size(root.side, root.side)
    }

    ShaderEffect {
        id: across
        width: root.side; height: root.side
        visible: false
        blending: false
        property var sourceTexture: layers
        property real sigma: 50 / 480 * root.side
        property vector2d stepSize: Qt.vector2d(1 / root.side, 0)
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_tvos_blur.frag.qsb"
        layer.enabled: true
        layer.format: root.layerFormat
        layer.smooth: true
        layer.textureSize: Qt.size(root.side, root.side)
    }

    ShaderEffect {
        id: down
        width: root.side; height: root.side
        visible: false
        blending: false
        property var sourceTexture: across
        property real sigma: 50 / 480 * root.side
        property vector2d stepSize: Qt.vector2d(0, 1 / root.side)
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_tvos_blur.frag.qsb"
        layer.enabled: true
        layer.format: root.layerFormat
        layer.smooth: true
        layer.textureSize: Qt.size(root.side, root.side)
    }

    ShaderEffect {
        anchors.fill: parent
        blending: false
        property var blurred: down
        property var meshTo: meshImage
        property vector2d itemSize: Qt.vector2d(width, height)
        // The grain moves 30 times a second.
        property real frame: Math.floor(root.time * 30) % 997
        property real shading: root.shade
        mesh: GridMesh { resolution: Qt.size(32, 32) }
        vertexShader: root.flat ? "qrc:/shaders/default_300es.vert.qsb" : "qrc:/shaders/amlbg_tvos.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_tvos.frag.qsb"
    }
}
