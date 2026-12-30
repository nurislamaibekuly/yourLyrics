pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import YourLyrics 1.0
import "../chrome"
import "../ui"
import "../lyrics"
import "../solarium/SolariumSprings.js" as Springs

// Fills the window with a slow scene and one lyric line at a time. Opens from the menu or
// after a while without input, and closes on the first touch, key or mouse movement.
Item {
    id: root

    required property var nowPlaying
    required property var theme
    property string scene: appSettings.ambientScene
    property bool open: false
    property bool showPronunciation: false
    property bool showTranslation: false
    // The player's cover, which the scene opens out of and closes back into.
    property rect coverRect: Qt.rect(width / 2, height / 2, 1, 1)
    property real coverCornered: 0
    // Fully covers the player, which then has no need to draw.
    readonly property bool covers: open && reveal > 0.999
    signal closeRequested()

    readonly property bool upright: height > width
    readonly property real unit: Math.min(width, height * 1.7)

    visible: reveal > 0.001

    // 0 = the cover in the player, 1 = the whole window. A spring, so it can turn around halfway.
    property real reveal: 0
    onOpenChanged: {
        if (open && reveal < 0.01)
            turn = 0
        glide.go(open ? 1 : 0)
    }
    FrameAnimation {
        id: glide
        property var spring: null
        function go(target) {
            const response = target > 0 ? 0.95 : 0.62
            if (spring)
                Springs.retargetAnalyticalSpring(spring, target, response, 1.0)
            else
                spring = Springs.makeAnalyticalSpring(root.reveal, target, response, 1.0)
            running = true
        }
        onTriggered: {
            if (!spring) { running = false; return }
            Springs.stepAnalyticalSpring(spring, Math.min(frameTime, 0.05))
            const done = Springs.isAnalyticalSettled(spring, 0.0005, 0.002)
            root.reveal = done ? spring.target : spring.value
            if (done) {
                spring = null
                running = false
            }
        }
    }
    function smooth(from, to, x) {
        const t = Math.max(0, Math.min(1, (x - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
    // Words come once the scene has room for them.
    readonly property bool wordsIn: open && reveal > 0.6

    // Evenings are warmer and nights dimmer, so it never lights up a dark room.
    property date now: new Date()
    readonly property real hour: now.getHours() + now.getMinutes() / 60
    readonly property real night: hour < 6 || hour >= 23 ? 1
        : hour < 8 ? (8 - hour) / 2
        : hour >= 19 ? (hour - 19) / 4 : 0
    Timer {
        running: root.visible
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const time = new Date()
            if (time.getMinutes() !== root.now.getMinutes() || time.getHours() !== root.now.getHours())
                root.now = time
        }
    }

    readonly property string shownTitle: (songFiles.namesRevision, songFiles.shownTitle(nowPlaying.title, nowPlaying.artist))
    readonly property string shownArtist: (songFiles.namesRevision, songFiles.shownArtist(nowPlaying.title, nowPlaying.artist))

    // --- Sung or not ---
    property bool resting: false // nothing is sung: show the time and the song
    readonly property var lines: nowPlaying.lyrics
    onVisibleChanged: if (!visible) resting = false

    // In a long gap the words leave and the song's name comes back. They return a moment
    // before the next line, which has to rise into place first.
    function sungAt(position) {
        const lead = 1.3
        let end = -Infinity
        let next = Infinity
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i]
            if (line.isCredit || !(line.text || "").trim().length)
                continue
            if (line.time > position + lead) {
                next = line.time
                break
            }
            end = Math.max(end, line.end > line.time ? line.end : line.time + 5)
        }
        return position <= end + 1.2 || next - end <= 5
    }

    property real clock: 0
    property real turn: 0
    property real spin: nowPlaying.playing ? 1 : 0
    Behavior on spin { NumberAnimation { duration: 1800; easing.type: Easing.InOutQuad } }
    FrameAnimation {
        running: root.visible && (Qt.platform.os !== "android" || Qt.application.state === Qt.ApplicationActive)
        onTriggered: {
            const step = Math.min(frameTime, 0.1)
            root.clock += step
            root.turn = (root.turn + step * root.spin * 0.72) % (2 * Math.PI)
            const position = root.nowPlaying.livePosition() + appSettings.lyricsOffsetMs / 1000
            root.resting = root.wordsIn && !root.sungAt(position)
        }
    }

    // --- Covers: the last one stays under the next while they melt together ---
    readonly property string wantedCover: nowPlaying.artwork.length ? nowPlaying.artwork : "qrc:/shared/fallback.png"
    property bool firstUp: true
    property real blend: 1
    readonly property Image frontCover: firstUp ? coverA : coverB
    onWantedCoverChanged: takeCover()
    Component.onCompleted: coverA.source = wantedCover
    function takeCover() {
        if (blend < 1 || nowPlaying.artworkPending === true || String(frontCover.source) === wantedCover)
            return
        const next = firstUp ? coverB : coverA
        if (String(next.source) === wantedCover && next.status === Image.Ready)
            coverReady(next)
        else
            next.source = wantedCover
    }
    function coverReady(image) {
        if (image === frontCover || image.status !== Image.Ready || String(image.source) !== wantedCover)
            return
        firstUp = !firstUp
        if (visible) blendAnim.restart()
        else blend = 1
    }
    NumberAnimation {
        id: blendAnim
        target: root
        property: "blend"
        from: 0
        to: 1
        duration: 2600
        onFinished: root.takeCover()
    }
    component Cover: Image {
        visible: false
        width: 512
        height: 512
        sourceSize: Qt.size(1024, 1024)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        onStatusChanged: root.coverReady(this)
    }
    Cover { id: coverA }
    Cover { id: coverB }
    readonly property Image backCover: firstUp ? coverB : coverA
    // Square and with smaller copies for the blurred parts, whatever shape the picture has.
    component CoverTexture: ShaderEffectSource {
        visible: false
        width: 512
        height: 512
        textureSize: Qt.size(1024, 1024)
        mipmap: true
        smooth: true
    }
    CoverTexture { id: textureA; sourceItem: coverA }
    CoverTexture { id: textureB; sourceItem: coverB }
    readonly property Item coverAfter: firstUp ? textureA : textureB
    // Until a second cover has loaded there is only one to show.
    readonly property Item coverBefore: backCover.status !== Image.Ready ? coverAfter : firstUp ? textureB : textureA

    // --- Scenes ---
    Item {
        id: stage
        anchors.fill: parent
        opacity: root.smooth(0.0, 0.05, root.reveal)
        layer.enabled: root.visible && root.reveal < 0.999
        layer.smooth: true
        layer.effect: ShaderEffect {
            property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property real artLeft: root.coverRect.x
            property real artTop: root.coverRect.y
            property real artSize: root.coverRect.width
            property real open: root.smooth(0.0, 0.96, root.reveal)
            property real begin: 0.45 - 1.5 * root.coverCornered
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/immersive_open.frag.qsb"
        }

    Rectangle { anchors.fill: parent; color: "#000000" }

    component Scene: Loader {
        id: sceneLoader
        required property string name
        property bool wanted: root.scene === name
        anchors.fill: parent
        opacity: wanted ? 1 : 0
        active: root.visible && (wanted || opacity > 0.001)
        Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
    }

    Scene {
        name: "drift"
        sourceComponent: ShaderEffect {
            property vector2d size: Qt.vector2d(width, height)
            property real time: root.clock
            property real change: root.blend
            property real upright: root.upright ? 1 : 0
            property real open: root.reveal
            property vector4d art: Qt.vector4d(root.coverRect.x, root.coverRect.y, Math.max(1, root.coverRect.width), 0)
            property var before: root.coverBefore
            property var after: root.coverAfter
            fragmentShader: "qrc:/shaders/ambient_drift.frag.qsb"
        }
    }

    Scene {
        name: "vinyl"
        sourceComponent: Item {
            id: vinyl
            Backdrop {
                anchors.fill: parent
                nowPlaying: root.nowPlaying
                theme: root.theme
                lyricsVisible: true
                drivesLoudness: false
            }
            Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.42 }
            ShaderEffect {
                id: record
                // Its label starts as the cover in the player.
                readonly property real startSide: root.coverRect.width / (0.375 * 0.92)
                readonly property real endSide: root.upright ? vinyl.width * 1.02 : Math.min(vinyl.height * 0.96, vinyl.width * 0.53)
                readonly property real endX: root.upright ? (vinyl.width - endSide) / 2 : vinyl.width * 0.985 - endSide
                readonly property real endY: root.upright ? -endSide * 0.16 : (vinyl.height - endSide) / 2
                readonly property real startX: root.coverRect.x + (root.coverRect.width - startSide) / 2
                readonly property real startY: root.coverRect.y + (root.coverRect.width - startSide) / 2
                width: startSide + (endSide - startSide) * root.reveal
                height: width
                x: startX + (endX - startX) * root.reveal
                y: startY + (endY - startY) * root.reveal
                property vector2d size: Qt.vector2d(width, height)
                // Upright again by the time it is the cover.
                property real turn: (root.turn > Math.PI ? root.turn - 2 * Math.PI : root.turn) * root.smooth(0.05, 0.95, root.reveal)
                property real change: root.blend
                property var before: root.coverBefore
                property var after: root.coverAfter
                blending: true
                fragmentShader: "qrc:/shaders/ambient_vinyl.frag.qsb"
            }
        }
    }

    Scene {
        name: "night"
        sourceComponent: ShaderEffect {
            property vector2d size: Qt.vector2d(width, height)
            property real time: root.clock
            property real change: root.blend
            property var before: root.coverBefore
            property var after: root.coverAfter
            property real open: root.reveal
            property vector4d art: Qt.vector4d(root.coverRect.x, root.coverRect.y, Math.max(1, root.coverRect.width), 0)
            fragmentShader: "qrc:/shaders/ambient_night.frag.qsb"
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0.03, 0.01, 0.0, 1)
        opacity: 0.26 * root.night
        visible: opacity > 0.001
    }

    }

    // --- Words ---
    readonly property bool centered: scene === "night"
    readonly property real margin: Math.round(root.width * 0.065)
    Item {
        id: words
        // Wanders a few pixels over minutes, so nothing burns into a TV.
        x: root.margin + Math.round(6 * Math.sin(root.clock * 0.021))
        y: Math.round(5 * Math.sin(root.clock * 0.017 + 1))
        width: root.centered ? root.width - 2 * root.margin
            : root.upright ? root.width - 2 * root.margin
            : root.width * (root.scene === "vinyl" ? 0.40 : 0.50)
        height: root.height
        // In and out like the lyrics beside the player.
        property real shown: root.wordsIn ? 1 : 0
        Behavior on shown {
            NumberAnimation {
                duration: root.wordsIn ? root.theme.toggleDuration : root.theme.toggleDisableDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
            }
        }
        opacity: shown * (1 - 0.10 * root.night)
        visible: opacity > 0.001
        scale: 0.95 + 0.05 * shown
        readonly property real middle: root.centered ? height * 0.44
            : root.upright ? height * 0.74 : height * 0.5
        readonly property real lineSize: Math.max(24, root.unit * (root.upright ? 0.088 : root.centered ? 0.052 : 0.050)
                                                  * appSettings.lyricsFontVh / 5.0)

        // The lyrics as beside the player, with only the lines around the current one showing.
        LyricsSpringEngine {
            id: ambientEngine
            lineBlur: appSettings.lineBlur
            iosMotion: appSettings.iosLyrics
            lineScale: appSettings.lineScale
            enhancedLineContrast: appSettings.enhancedLineContrast
            lineFadeTransition: appSettings.lineFadeTransition
            fadeCompletedLines: appSettings.fadeCompletedLines
            accelerateFill: appSettings.accelerateFill
        }
        Loader {
            id: lyrics
            readonly property real above: Math.round(words.lineSize * 3.8)
            // The lines fill 0.85 of their view, so it reaches past the words' own width.
            width: root.centered ? parent.width
                : Math.min(parent.width / root.theme.lyricsWidthCoefficient, root.width - 2 * root.margin)
            y: Math.round(words.middle) - above
            height: Math.min(above + Math.round(words.lineSize * 5.2), words.height - y)
            active: root.visible
            asynchronous: true // the scene is opening meanwhile
            enabled: false // any touch closes the scene
            opacity: root.resting ? 0 : 1
            visible: opacity > 0.001
            Behavior on opacity {
                id: lyricsFade
                SequentialAnimation {
                    // The time goes first; then there is room for the lines.
                    PauseAnimation { duration: lyricsFade.targetValue > 0 ? 300 : 0 }
                    NumberAnimation { duration: 600; easing.type: Easing.InOutQuad }
                }
            }
            sourceComponent: LyricsColumn {
                engine: ambientEngine
                nowPlaying: root.nowPlaying
                theme: root.theme
                tvLook: appSettings.tvLyrics
                oldMacLook: appSettings.oldMacLyrics
                controlsIdle: true
                centered: root.centered
                showPronunciation: root.showPronunciation
                showTranslation: root.showTranslation
                windowWidth: root.width
                windowHeight: root.height
                fontSizeOverride: words.lineSize
                anchorOverride: lyrics.above
                maskStopsOverride: Qt.vector4d(words.lineSize * 2.2, words.lineSize * 5.4, height, height)
            }
        }

        // The time and the song, while nothing is sung.
        Column {
            id: idle
            readonly property bool shown: root.resting
            width: parent.width
            y: Math.round(words.middle - height / 2)
            spacing: Math.round(words.lineSize * 0.12)
            opacity: shown ? 1 : 0
            visible: opacity > 0.001
            Behavior on opacity {
                id: idleFade
                SequentialAnimation {
                    PauseAnimation { duration: idleFade.targetValue > 0 ? 450 : 0 }
                    NumberAnimation { duration: idleFade.targetValue > 0 ? 1100 : 350; easing.type: Easing.InOutQuad }
                }
            }

            component Label: FadedText {
                width: parent.width
                color: "#ffffff"
                font.family: root.theme.fontFamily
                horizontalAlignment: root.centered ? Text.AlignHCenter : Text.AlignLeft
                elide: Text.ElideRight
            }
            // The digits roll like the times under the progress bar. What some languages add
            // around them, such as PM, is plain text.
            Row {
                id: time
                readonly property string full: root.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                readonly property var parts: full.match(/^([^0-9]*)([0-9]+[:.][0-9]+)(.*)$/) || ["", full, "", ""]
                readonly property real size: Math.round(words.lineSize * 1.9)
                x: root.centered ? Math.round((parent.width - width) / 2) : 0

                FontMetrics {
                    id: digitMetrics
                    font.family: digits.fontFamily
                    font.pixelSize: time.size
                }
                component Around: Text {
                    visible: text.length > 0
                    color: "#ffffff"
                    font.family: root.theme.fontFamily
                    font.pixelSize: time.size
                    font.weight: Font.DemiBold
                    y: digitMetrics.ascent - baselineOffset // on the same line as the digits
                    // Lights up what is behind it, like the digits.
                    layer.enabled: visible
                    layer.smooth: true
                    layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * digits.dpr)), Math.max(1, Math.ceil(height * digits.dpr)))
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                    }
                }
                Around { text: time.parts[1] }
                Item {
                    visible: time.parts[2].length > 0
                    width: digits.contentWidth
                    height: digits.contentHeight
                    Behavior on width {
                        enabled: digits.animate
                        NumberAnimation { duration: root.theme.toggleDuration; easing.type: Easing.OutCubic }
                    }
                    ClockDigits {
                        id: digits
                        readonly property string next: time.parts[2]
                        function minutes(text) {
                            const p = text.split(/[:.]/)
                            return p.length === 2 ? p[0] * 60 + p[1] * 1 : 0
                        }
                        onNextChanged: {
                            // Time only goes forward, over midnight as well.
                            countsDown = minutes(next) < minutes(text)
                            text = next
                        }
                        Component.onCompleted: text = next
                        y: -verticalPad
                        // Room for any time. Bound to contentWidth it would lay out the old text again.
                        width: time.size * 5
                        animate: idle.visible
                        fontSize: time.size
                        // The slider's spring, without its bounce, which is a jump at this size.
                        stiffness: 170
                        damping: 26
                        travel: 0.46
                        staggerMs: 10
                        // Big digits need no extra sharpness, only a texture that fits every phone.
                        dpr: Math.max(1, Math.min((Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2) * appSettings.uiScale,
                                                  220 / time.size))
                    }
                }
                Around { text: time.parts[3] }
            }
            Label {
                text: root.shownTitle
                visible: text.length > 0
                font.pixelSize: Math.round(words.lineSize * 0.56)
                font.weight: Font.DemiBold
                maximumLineCount: 2
                wrapMode: Text.Wrap
                opacity: 0.92
            }
            Label {
                text: root.shownArtist
                visible: text.length > 0
                font.pixelSize: Math.round(words.lineSize * 0.46)
                font.weight: Font.Medium
                opacity: 0.62
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.open
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.BlankCursor
        property real fromX: -1
        property real fromY: -1
        onEnabledChanged: fromX = -1
        onPositionChanged: function (mouse) {
            if (fromX < 0) {
                fromX = mouse.x
                fromY = mouse.y
            } else if (Math.hypot(mouse.x - fromX, mouse.y - fromY) > 8) {
                root.closeRequested()
            }
        }
        onPressed: root.closeRequested()
        onWheel: root.closeRequested()
    }
}
