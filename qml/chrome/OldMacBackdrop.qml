pragma ComponentBehavior: Bound
import QtQuick

// The full-screen player's backdrop from Apple Music on macOS 15, before macOS 26 changed it:
// three turning covers, one wide blur and a grid that sways between two shapes.
// Backdrop.qml feeds it the covers and the clock.
Item {
    id: root
    required property var artwork
    required property var prevArtwork
    required property real crossfade
    required property real time
    required property var pulse
    // Where the warped mesh can't run (OpenGL ES 2.0).
    required property bool flat
    required property string mesh
    // The grid of the song before, while the new one fades in over it.
    property string prevMesh: mesh
    property real meshMix: 1

    readonly property real aspect: width / Math.max(1, height)
    // Drawn small: nothing sharp is left after the blur.
    readonly property int layerWidth: Math.max(1, Math.round(aspect >= 1 ? 384 : 384 * aspect))
    readonly property int layerHeight: Math.max(1, Math.round(aspect >= 1 ? 384 / aspect : 384))
    readonly property real sigma: Math.hypot(layerWidth, layerHeight) * 0.0453947
    readonly property int layerFormat: GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.majorVersion < 3
        ? ShaderEffectSource.RGBA8 : ShaderEffectSource.RGBA16F
    // From one shape to the other in 1.75 s, slow at both ends.
    readonly property real sway: {
        const x = Math.acos(Math.sin(Math.PI * time / 1.75)) / Math.PI
        return x * x * (3 - 2 * x)
    }


    ShaderEffect {
        id: layers
        width: root.layerWidth; height: root.layerHeight
        visible: false
        blending: false
        property var artwork: root.artwork
        property var prevArtwork: root.prevArtwork
        property real time: root.time
        property real aspect: root.aspect
        property real crossfade: root.crossfade
        property real swell: root.pulse.spectrumScale
        property real saturation: 1.3 + root.pulse.saturationBoost
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/oldmac_layers.frag.qsb"
        layer.enabled: true
        layer.format: root.layerFormat
        layer.smooth: true
        layer.textureSize: Qt.size(root.layerWidth, root.layerHeight)
    }

    component Blur: ShaderEffect {
        width: root.layerWidth; height: root.layerHeight
        visible: false
        blending: false
        property var sourceTexture
        property real sigma: root.sigma
        property vector2d stepSize
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_tvos_blur.frag.qsb"
        layer.enabled: true
        layer.format: root.layerFormat
        layer.smooth: true
        layer.textureSize: Qt.size(root.layerWidth, root.layerHeight)
    }
    Blur { id: across; sourceTexture: layers; stepSize: Qt.vector2d(1 / root.layerWidth, 0) }
    Blur { id: down; sourceTexture: across; stepSize: Qt.vector2d(0, 1 / root.layerHeight) }

    component Warp: ShaderEffect {
        id: warp
        required property string grid
        Image { id: fromMesh; visible: false; source: warp.grid + "-from.png"; smooth: false }
        Image { id: toMesh; visible: false; source: warp.grid + "-to.png"; smooth: false }
        anchors.fill: parent
        // The stored edge can sit a pixel inside the window's.
        scale: 1.01
        blending: false
        property var blurred: down
        property var meshFrom: fromMesh
        property var meshTo: toMesh
        property vector2d itemSize: Qt.vector2d(width, height)
        property real pinchMix: 1
        property real warpMix: root.sway
        property real contrast: 1
        property real saturation: 2
        // One cell for each point stored in the mesh pictures, or the folds show.
        mesh: GridMesh { resolution: Qt.size(20, 20) }
        vertexShader: root.flat ? "qrc:/shaders/default_300es.vert.qsb" : "qrc:/shaders/amlbg_pinch.vert.qsb"
        fragmentShader: "qrc:/shaders/oldmac.frag.qsb"
    }
    Warp { grid: root.meshMix < 1 ? root.prevMesh : root.mesh }
    Warp { grid: root.mesh; blending: true; opacity: root.meshMix; visible: root.meshMix < 1 }
}
