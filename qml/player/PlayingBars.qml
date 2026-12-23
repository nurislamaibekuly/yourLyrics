import QtQuick

// The little bars that move while a song plays and settle down when it pauses.
// One shader draws them all and its clock runs on the render thread.
ShaderEffect {
    id: root

    property bool playing: false
    property color color: "#ffffff"
    property int count: 6
    property real barWidth: 1.8
    property real spacing: 1.8
    property real radius: barWidth / 2
    property real rest: 0
    property bool fromBottom: false
    property real falloff: 0.55
    // The song's own levels where its audio can be heard, instead of made-up motion.
    property bool listen: false

    readonly property real gap: spacing
    readonly property real fromBase: fromBottom ? 1 : 0
    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property bool hearing: listen && loudnessTap.barsHeard
    readonly property vector3d low: loudnessTap.barsLow
    readonly property vector3d high: loudnessTap.barsHigh

    property real real: hearing ? 1 : 0
    Behavior on real { NumberAnimation { duration: 300 } }
    property real moving: playing ? 1 : 0
    Behavior on moving { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    // All periods in the shader fit a whole number of times into this, so it never jumps.
    property real phase: 0
    UniformAnimator on phase {
        from: 0
        to: 6298.5
        duration: 6298500
        loops: Animation.Infinite
        running: root.visible && (root.playing || root.moving > 0.001)
    }

    Binding {
        target: loudnessTap
        property: "barsWanted"
        value: true
        when: root.listen && root.visible && root.playing
    }

    implicitWidth: count * barWidth + (count - 1) * spacing
    implicitHeight: 14
    width: implicitWidth
    height: implicitHeight
    blending: true
    fragmentShader: "qrc:/shaders/playing_bars.frag.qsb"
}
