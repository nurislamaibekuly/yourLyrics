import QtQuick

// A wave of light from a pressed button across the whole window, which bends and blurs
// for a moment as it passes, then a glow around the edge that moves with the music and fades.
Item {
    id: root

    // The scene that bends. Drawn through this item only while it does.
    property Item scene: null
    property real cornerRadius: 0
    property real loudness: 0
    // Extra scaling between this item and the screen.
    property real pixelScale: 1

    readonly property real travel: 0.40
    // The wave is over everywhere.
    readonly property real settled: travel + 0.6
    property real holdFor: 2.6
    readonly property real fadeFor: 1.3

    property point origin: Qt.point(0, 0)
    property real time: 0
    property real leaving: 1
    property real beat: 0
    readonly property bool running: clock.running

    visible: running

    function play(x, y) {
        origin = Qt.point(x, y)
        time = 0
        leaving = 1
        beat = 0
        fadeOut.stop()
        clock.start()
    }
    // Ends early, for when the thing it announced is switched off again.
    function stop() {
        if (running)
            fadeOut.restart()
    }

    NumberAnimation {
        id: fadeOut
        target: root
        property: "leaving"
        to: 0
        duration: 260
        easing.type: Easing.OutQuad
        onFinished: clock.stop()
    }

    FrameAnimation {
        id: clock
        onTriggered: {
            // Starting up can hold a frame back; the wave waits instead of skipping.
            root.time += Math.min(frameTime, 1 / 30)
            const target = Math.max(0, Math.min(1, root.loudness))
            root.beat += (target - root.beat) * Math.min(1, frameTime * (target > root.beat ? 22 : 7))
            if (root.time > root.settled + root.holdFor + root.fadeFor)
                stop()
        }
    }

    ShaderEffectSource {
        id: bent
        readonly property bool inUse: root.running && root.time < root.travel + 0.62 && root.leaving === 1
        sourceItem: inUse ? root.scene : null
        hideSource: inUse
        live: true
        smooth: true
        visible: false
        textureSize: Qt.size(Math.ceil(root.width * root.pixelScale * Screen.devicePixelRatio),
                             Math.ceil(root.height * root.pixelScale * Screen.devicePixelRatio))
    }

    ShaderEffect {
        anchors.fill: parent
        blending: true
        property var source: bent
        property real bend: bent.inUse ? 1 : 0
        property size size: Qt.size(width, height)
        property point origin: root.origin
        property real corner: root.cornerRadius
        property real time: root.time
        property real travel: root.travel
        property real beat: root.beat
        property real rim: {
            const left = root.settled + root.holdFor + root.fadeFor - root.time
            const x = Math.max(0, Math.min(1, left / root.fadeFor))
            return x * x * (3 - 2 * x)
        }
        opacity: root.leaving
        fragmentShader: "qrc:/shaders/wave_glow.frag.qsb"
    }
}
