import QtQuick
import QtQuick.Window
import YourLyrics 1.0
import "Sung.js" as Sung

// The line being sung, in a capsule that fits it, readable over anything. Made for FloatingLyrics.
Item {
    id: root

    required property var nowPlaying
    required property var theme
    property bool showPronunciation: false
    property bool showTranslation: false
    property real textSize: 20
    property string look: "dark" // "dark", "light" or "cover"
    // The system blurs what is behind the capsule, so its own colour can be thin.
    property bool glass: false
    // Shows where the words go though nothing is sung.
    property bool placing: false
    // The pointer is on it and can drag it.
    property bool held: false

    readonly property real wantedWidth: Math.round(textSize * 32)
    readonly property real wantedHeight: Math.round(textSize * 6.4)
    readonly property bool shown: sung || placing
    readonly property rect box: Qt.rect(pill.x, pill.y, pill.width, pill.height)
    readonly property real boxRadius: pill.radius
    readonly property real boxOpacity: pill.opacity

    readonly property var lines: nowPlaying.lyrics || []
    property bool sung: false
    function see() {
        sung = nowPlaying.playing && lines.length > 0
            && Sung.sungAt(lines, nowPlaying.livePosition() + appSettings.lyricsOffsetMs / 1000)
    }
    Timer {
        interval: 200
        repeat: true
        running: root.nowPlaying.playing && root.lines.length > 0
        triggeredOnStart: true
        onTriggered: root.see()
        // A short pause keeps the line; a longer one clears the screen.
        onRunningChanged: if (!running) pauseTimer.restart()
    }
    Timer { id: pauseTimer; interval: 2500; onTriggered: root.see() }

    // The size of what is sung now. Between two lines it stays as it was.
    property real sungWidth: 0
    property real sungHeight: 0
    property real sungAbove: 0
    Timer {
        interval: 50
        repeat: true
        running: words.visible
        triggeredOnStart: true
        onTriggered: {
            const now = column.sungBox()
            if (!now)
                return
            root.sungWidth = now.width
            root.sungHeight = now.height
            root.sungAbove = now.above
        }
    }

    LyricsSpringEngine {
        id: wordsEngine
        lineBlur: false // small words, over a busy screen
        iosMotion: appSettings.iosLyrics
        lineScale: false
        enhancedLineContrast: appSettings.enhancedLineContrast
        lineFadeTransition: appSettings.lineFadeTransition
        fadeCompletedLines: true
        accelerateFill: appSettings.accelerateFill
    }

    readonly property color ink: look === "light" ? "#1a1a1c" : "#ffffff"
    readonly property bool sample: placing && !sung

    Item {
        id: pill
        readonly property real padX: root.textSize * 0.95
        readonly property real padY: root.textSize * 0.55
        // A little further in than from the top, so its corners clear the round end.
        readonly property real artGap: root.textSize * 0.62
        readonly property real artSize: root.textSize * 1.42
        readonly property real artRoom: artGap + artSize + root.textSize * 0.6 - padX
        readonly property real radius: Math.min(height / 2, root.textSize * 1.16)
        readonly property real middle: root.textSize * 2.4
        readonly property real innerWidth: root.sample ? hint.implicitWidth : root.sungWidth
        readonly property real innerHeight: root.sample ? hint.implicitHeight : root.sungHeight
        readonly property real innerTop: middle - (root.sample ? innerHeight / 2 : root.sungAbove)
        // It appears in its place and moves from line to line after that.
        readonly property bool moves: opacity > 0.05
        width: Math.min(root.width - 12, Math.max(root.textSize * 3, innerWidth + 2 * padX + artRoom))
        height: Math.min(root.height - 12, innerHeight + 2 * padY)
        x: (root.width - width) / 2
        y: Math.max(6, Math.min(root.height - 6 - height, innerTop - padY))
        component Glide: NumberAnimation {
            duration: 520
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
        Behavior on width { enabled: pill.moves; Glide {} }
        Behavior on height { enabled: pill.moves; Glide {} }
        Behavior on y { enabled: pill.moves; Glide {} }
        opacity: root.shown && (root.sample || root.sungWidth > 0) ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 450; easing.type: Easing.InOutQuad } }

        ShaderEffect {
            readonly property real room: root.textSize * 0.9
            anchors.fill: parent
            anchors.margins: -room
            visible: pill.opacity > 0.001
            property vector2d size: Qt.vector2d(Math.max(1, pill.width), Math.max(1, pill.height))
            property real margin: room
            property real radius: pill.radius
            property real melt: root.look === "cover" && art.status === Image.Ready ? 1 : 0
            property real edge: root.held ? 0.75 : root.look === "light" ? 0.7 : 0.3
            property color fill: root.look === "light" ? Qt.rgba(0.97, 0.97, 0.98, root.glass ? 0.45 : 0.94)
                : root.look === "cover" ? Qt.rgba(0.11, 0.11, 0.12, root.glass ? 0.62 : 0.96)
                : Qt.rgba(0.11, 0.11, 0.12, root.glass ? 0.36 : 0.9)
            Behavior on edge { NumberAnimation { duration: 180 } }
            property var art: art
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/floating_pill.frag.qsb"
        }
        Image {
            id: art
            visible: false
            width: 32
            height: 32
            sourceSize: Qt.size(32, 32)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            source: root.nowPlaying.artwork.length ? root.nowPlaying.artwork : "qrc:/shared/fallback.png"
        }
        Text {
            id: hint
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: pill.artRoom / 2
            text: "Your lyrics show up here"
            color: root.ink
            opacity: root.sample ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 250 } }
            font.family: root.theme.fontFamily
            font.pixelSize: root.textSize
            font.weight: Font.DemiBold
        }
        Item {
            id: cover
            x: pill.artGap
            y: (parent.height - height) / 2
            width: pill.artSize
            height: width
            layer.enabled: pill.opacity > 0.001
            layer.smooth: true
            layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                property vector2d size: Qt.vector2d(Math.max(1, cover.width), Math.max(1, cover.height))
                property real radius: cover.width * 0.24
                property real bleedProgress: 0
                property real fadeX: 0
                property real fadeStart: 0
            }
            Image {
                anchors.fill: parent
                sourceSize: Qt.size(192, 192)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                retainWhileLoading: true
                mipmap: true
                source: art.source
            }
        }
    }

    Item {
        id: words
        anchors.fill: parent
        opacity: root.sung ? pill.opacity : 0
        // Lines need to be laid out before their capsule has a size.
        visible: root.sung || opacity > 0.001
        layer.enabled: visible
        layer.smooth: true
        layer.effect: ShaderEffect {
            property real high: Math.max(1, height)
            property vector2d rows: Qt.vector2d(pill.y, pill.y + pill.height)
            property real soft: root.textSize * 0.4
            property color ink: root.ink
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/floating_words.frag.qsb"
        }

        LyricsColumn {
            id: column
            x: root.textSize * 2.4 + pill.artRoom / 2
            width: parent.width - root.textSize * 4.8
            fontWeight: Font.DemiBold
            height: parent.height
            enabled: false
            engine: wordsEngine
            nowPlaying: root.nowPlaying
            theme: root.theme
            tvLook: appSettings.tvLyrics
            oldMacLook: appSettings.oldMacLyrics
            controlsIdle: true
            shareOnHold: false
            centered: true
            showPronunciation: root.showPronunciation
            showTranslation: root.showTranslation
            windowWidth: root.width
            windowHeight: root.height
            fontSizeOverride: root.textSize
            anchorOverride: pill.middle
            maskStopsOverride: Qt.vector4d(1, height, height, height)
        }
    }
}
