import QtQuick
import QtQuick.Window
import YourLyrics 1.0
import "../ui"

// One big lyric line that comes in, fills as it is sung and drifts away.
Item {
    id: root

    required property var theme
    property var line: null
    property real fontSize: 60
    property bool centered: false
    property bool current: false
    readonly property bool gone: !current && presence < 0.001
    property real presence: 0
    readonly property real textHeight: words.contentHeight

    height: textHeight
    visible: presence > 0.001
    opacity: presence
    transform: Translate { y: root.fontSize * (root.current ? 0.45 : -0.35) * (1 - root.presence) }

    onCurrentChanged: {
        enter.stop()
        leave.stop()
        if (current) enter.start()
        else leave.start()
    }
    SequentialAnimation {
        id: enter
        // The last line makes room first.
        PauseAnimation { duration: 140 }
        NumberAnimation { target: root; property: "presence"; to: 1; duration: 700; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] }
    }
    NumberAnimation { id: leave; target: root; property: "presence"; to: 0; duration: 420; easing.type: Easing.InOutQuad }

    // Without word times the whole line is lit.
    function advance(position, seconds) {
        if (line)
            words.previewPlayback(words.hasWords ? position : 1e9, seconds, 1.0, 0.36, true)
    }

    LyricLineItem {
        id: words
        readonly property real pad: Math.round(root.fontSize * 0.6)
        x: (root.centered ? Math.round((root.width - contentWidth) / 2) : 0) - pad
        y: -pad
        width: root.width + 2 * pad
        height: Math.max(1, contentHeight) + 2 * pad
        padding: pad
        lineWidth: root.width
        text: root.line ? (root.line.text || "") : ""
        words: root.line ? (root.line.words || []) : []
        censor: appSettings.explicitFilter
        iosMotion: appSettings.iosLyrics
        tvMotion: appSettings.tvLyrics
        pointScale: Screen.height / 1080
        fontFamily: root.theme.fontFamily
        arabicFontFamily: root.theme.arabicFontFamily
        fontSize: root.fontSize
        fontWeight: appSettings.lyricsWeight
        textCase: appSettings.lyricsTextCase
        lineHeightFactor: 1.14
        rtl: /[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]/.test(text)
        rightAligned: rtl && !root.centered
        // The words still to come are see-through.
        layer.enabled: root.visible
        layer.smooth: true
        layer.textureSize: Qt.size(Math.ceil(width * dpr), Math.ceil(height * dpr))
        layer.effect: BlendEffect {}
        dpr: Screen.devicePixelRatio * appSettings.uiScale
    }
}
