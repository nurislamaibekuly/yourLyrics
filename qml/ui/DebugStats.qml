import QtQuick

// Small frame-rate readout for Developer options.
SmoothRect {
    id: stats
    property var theme: null

    visible: false
    width: label.implicitWidth + 20
    height: label.implicitHeight + 12
    radius: 10
    color: "#a6000000"
    border.color: "#33ffffff"
    border.width: 1

    property real fps: 0
    property real worstMs: 0
    property real windowTime: 0
    property int windowFrames: 0
    property real windowWorst: 0

    FrameAnimation {
        running: stats.visible
        onTriggered: {
            stats.windowTime += frameTime
            stats.windowFrames += 1
            stats.windowWorst = Math.max(stats.windowWorst, frameTime * 1000)
            if (stats.windowTime >= 0.5) {
                stats.fps = stats.windowFrames / stats.windowTime
                stats.worstMs = stats.windowWorst
                stats.windowTime = 0
                stats.windowFrames = 0
                stats.windowWorst = 0
            }
        }
    }

    DebugInfo { id: info }

    Text {
        id: label
        anchors.centerIn: parent
        color: "white"
        font.pixelSize: 12
        text: Math.round(stats.fps) + " fps · worst " + stats.worstMs.toFixed(1) + " ms\n" + info.graphics
    }
}
