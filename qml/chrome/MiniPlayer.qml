pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtCore
import QtQuick.Effects
import YourLyrics 1.0
import "../ui"
import "../player"
import "../lyrics"
import "../solarium"

// Small always-on-top square player, laid out like Music on Apple's HomeView. Every size is
// a share of the window, measured from it, so it looks the same however big it is:
// the cover in the middle with the track over its foot, controls along the bottom.
// Pressing the cover fills the window with it. With lyrics up, the controls hide
// when the pointer rests.
Window {
    id: mini

    required property var nowPlaying
    // The person's own title and artist for this song, or the player's.
    readonly property string shownTitle: (songFiles.namesRevision, songFiles.shownTitle(nowPlaying.title, nowPlaying.artist))
    readonly property string shownArtist: (songFiles.namesRevision, songFiles.shownArtist(nowPlaying.title, nowPlaying.artist))
    required property var theme
    property bool explicit: false
    property bool showPronunciation: false
    property bool showTranslation: false
    property bool lyricsWanted: false
    property bool lyricsAvailable: true
    readonly property bool lyricsOn: lyricsWanted && lyricsAvailable
    signal expandRequested()
    signal sourcesRequested(Item anchor)

    function menuItems() {
        const star = nowPlaying.artist.length === 0 ? [] : [{
            label: favorites.has(nowPlaying.title, nowPlaying.artist) ? "Undo favorite" : "Favorite",
            symbol: "qrc:/icons/sym-star.png", onSelect: function () { favorites.toggleCurrent() } }]
        return star.concat([
            { label: "Resync lyrics", symbol: "qrc:/icons/sym-resync.png", onSelect: function () {
                if (typeof nowPlaying.refresh === "function") nowPlaying.refresh() } },
            { label: "Clock when paused", symbol: "qrc:/icons/sym-clock.png", checked: clockWhenPaused, onSelect: function () { clockWhenPaused = !clockWhenPaused } },
            { label: "Keep on top", symbol: "qrc:/icons/sym-pin.png", checked: pinned, onSelect: function () { setPinned(!pinned) } },
            { label: "Open full player", symbol: "qrc:/icons/sym-mini.png", onSelect: function () { expandRequested() } }
        ])
    }
    function showMenu(anchor, items) {
        menu.openAt(anchor, items, anchor.y < height / 2 ? "bottom-end" : "top-end")
    }

    // The cover fills the window, everything else out of the way.
    property bool artMaximized: false
    property real maxMix: 0
    // A critically damped spring, so a press halfway turns it round without a jolt.
    FrameAnimation {
        id: resizing
        property real speed: 0
        running: false
        onTriggered: {
            const target = mini.artMaximized ? 1 : 0
            const omega = 12.5
            const dt = Math.min(frameTime, 0.034)
            const off = mini.maxMix - target
            const push = (speed + omega * off) * dt
            const decay = Math.exp(-omega * dt)
            speed = (speed - omega * push) * decay
            const next = (off + push) * decay
            if (Math.abs(next) < 0.0008 && Math.abs(speed) < 0.01) {
                speed = 0
                mini.maxMix = target
                stop()
            } else {
                mini.maxMix = target + next
            }
        }
    }
    onArtMaximizedChanged: resizing.start()
    onLyricsOnChanged: if (lyricsOn) artMaximized = false
    // How much of the controls shows.
    readonly property real chrome: Math.max(0, 1 - maxMix / 0.5) * (1 - lyricsMix * (1 - reveal)) * (1 - clockMix)

    // Paused and left alone for a while, it turns into a clock.
    property bool clockWhenPaused: true
    property bool clockOn: false
    property real clockMix: clockOn ? 1 : 0
    Behavior on clockMix {
        NumberAnimation { duration: mini.clockOn ? 900 : 320; easing.type: Easing.InOutQuad }
    }
    property int clockDelay: 60000
    readonly property bool clockDue: visible && clockWhenPaused && !nowPlaying.playing && !menu.isOpen
    onClockDueChanged: if (!clockDue) clockOn = false
    Timer {
        id: clockTimer
        interval: mini.clockDelay
        running: mini.clockDue && !mini.clockOn
        onTriggered: mini.clockOn = true
    }
    // Things moving under a still pointer report it again; only a real move counts.
    property point lastPointer: Qt.point(-1, -1)
    function pointerMoved(at) {
        if (Math.abs(at.x - lastPointer.x) + Math.abs(at.y - lastPointer.y) < 2)
            return
        lastPointer = Qt.point(at.x, at.y)
        clockOn = false
        if (clockTimer.running)
            clockTimer.restart()
    }

    // Two fingers sideways on the cover skip, up and down change the volume. A mouse wheel
    // changes the volume. (A drag with the button held moves the window.)
    property real pull: 0 // how far the cover is dragged aside, in fingers' travel
    readonly property real pullLimit: width * 0.2
    readonly property bool pullReady: Math.abs(pull) >= pullLimit
    NumberAnimation {
        id: pullBack
        target: mini
        property: "pull"
        to: 0
        duration: 420
        easing.type: Easing.OutCubic
    }
    property string swipeAxis: ""
    property real swipeX: 0
    property real swipeY: 0
    property real volumeGoal: 0
    property bool volumeShown: false
    readonly property bool volumeWorks: nowPlaying.volumeAvailable !== false
    function nudgeVolume(by) {
        if (!volumeWorks)
            return
        // The goal is kept apart, as the device may round what it is given.
        if (!volumeShown)
            volumeGoal = nowPlaying.volume
        volumeGoal = Math.max(0, Math.min(1, volumeGoal + by))
        nowPlaying.setVolume(volumeGoal)
        volumeShown = true
        volumeTimer.restart()
    }
    Timer { id: volumeTimer; interval: 1100; onTriggered: mini.volumeShown = false }
    function endSwipe(commit) {
        swipeTimer.stop()
        if (swipeAxis === "x") {
            if (commit && pullReady && nowPlaying.controlsAvailable) {
                if (pull < 0) nowPlaying.next()
                else nowPlaying.previous()
            }
            pullBack.restart()
        }
        swipeAxis = ""
        swipeX = 0
        swipeY = 0
    }
    // In case the end of a swipe never arrives.
    Timer { id: swipeTimer; interval: 600; onTriggered: mini.endSwipe(false) }
    // dx and dy follow the fingers: right and down are positive.
    function swipe(phase, dx, dy) {
        if (phase === Qt.ScrollMomentum)
            return
        if (phase === Qt.ScrollBegin)
            endSwipe(false)
        if (phase === Qt.ScrollEnd) {
            endSwipe(true)
            return
        }
        swipeTimer.restart()
        swipeX += dx
        swipeY += dy
        if (swipeAxis === "" && Math.max(Math.abs(swipeX), Math.abs(swipeY)) > 6) {
            swipeAxis = Math.abs(swipeX) > Math.abs(swipeY) ? "x" : "y"
            if (swipeAxis === "x") pullBack.stop()
        }
        if (swipeAxis === "x")
            pull = nowPlaying.controlsAvailable ? swipeX : 0
        else if (swipeAxis === "y")
            nudgeVolume(-dy / 320)
    }

    // Without this a nested Window stays hidden while the main window is.
    transientParent: null
    // Resizable from every edge and corner, between these limits.
    readonly property real minSide: 300
    readonly property real maxSide: 560
    property real side: 340
    Settings {
        category: "miniPlayer"
        property alias side: mini.side
        property alias clockWhenPaused: mini.clockWhenPaused
    }
    // Opens where it was last left; the first time, over the middle of the full player.
    Settings {
        id: spot
        category: "miniPlayer"
        property bool known: false
        property int x: 0
        property int y: 0
    }
    property bool placed: false
    function place(over) {
        const cx = spot.x + width / 2, cy = spot.y + height / 2
        const reachable = spot.known && Qt.application.screens.some(function (s) {
            return cx >= s.virtualX && cx < s.virtualX + s.width && cy >= s.virtualY && cy < s.virtualY + s.height
        })
        x = reachable ? spot.x : Math.round(over.x + (over.width - width) / 2)
        y = reachable ? spot.y : Math.round(over.y + (over.height - height) / 2)
        placed = true
    }
    onXChanged: spotTimer.restart()
    onYChanged: spotTimer.restart()
    Timer {
        id: spotTimer
        interval: 300
        onTriggered: {
            if (!mini.placed || !mini.visible)
                return
            spot.x = mini.x
            spot.y = mini.y
            spot.known = true
        }
    }

    width: side
    minimumWidth: minSide
    maximumWidth: maxSide
    minimumHeight: minSide
    maximumHeight: maxSide
    height: side
    // The system resizes the window by its edges too, without going through the grips.
    onWidthChanged: squareTimer.restart()
    onHeightChanged: squareTimer.restart()
    Timer {
        id: squareTimer
        interval: 200
        onTriggered: {
            if (mini.width === mini.side && mini.height === mini.side)
                return
            mini.side = Math.max(mini.minSide, Math.min(mini.maxSide, mini.width))
            // Bound again: the size is put right even where side stayed the same.
            mini.width = Qt.binding(() => mini.side)
            mini.height = Qt.binding(() => mini.side)
        }
    }

    // 0 = artwork, 1 = lyrics; same timing as the full player's lyrics toggle.
    property real lyricsMix: lyricsOn ? 1 : 0
    Behavior on lyricsMix {
        NumberAnimation {
            duration: mini.theme.toggleDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
    }

    // Controls show while the pointer is over the window and recently moved,
    // and never hide from under a pointer that is resting on them.
    property bool awake: true
    readonly property bool overControls: pointer.point.position.y >= height * 0.8
        || pointer.point.position.y < height * 0.18
    readonly property bool controlsShown: (pointer.hovered && (awake || overControls))
        || menu.isOpen
    property real reveal: controlsShown ? 1 : 0
    Behavior on reveal {
        NumberAnimation { duration: 300; easing.type: Easing.InOutQuad }
    }
    function wake() {
        awake = true
        idleTimer.restart()
    }
    Timer {
        id: idleTimer
        interval: 2500
        onTriggered: mini.awake = false
    }
    flags: Qt.Window | Qt.FramelessWindowHint | (pinned ? Qt.WindowStaysOnTopHint : 0)
    color: "transparent"
    title: "yourLyrics Mini Player"

    // What WindowChrome asks of the window it decorates.
    readonly property string uiStyle: "macos"
    readonly property string effectiveUiStyle: "macos"
    readonly property bool flush: false
    readonly property bool fullscreen: false
    property bool pinned: true
    function setPinned(on) {
        pinned = on
        show()
    }
    function toggleFullscreen() { expandRequested() }

    property real position: 0
    readonly property real inset: width * 0.09
    readonly property real cornerRadius: width * 0.13
    // What unmuting goes back to; also right when it was muted from the keyboard.
    property real volumeBeforeMute: 0.3
    readonly property real heardVolume: nowPlaying.volume
    onHeardVolumeChanged: if (heardVolume > 0.02) volumeBeforeMute = heardVolume

    onClosing: function (close) {
        close.accepted = false
        mini.expandRequested()
    }

    Timer {
        interval: 200
        repeat: true
        running: mini.visible
        triggeredOnStart: true
        onTriggered: mini.position = mini.nowPlaying.livePosition()
    }

    // Its own engine: the hidden main window keeps the shared one.
    LyricsSpringEngine {
        id: miniEngine
        lineBlur: appSettings.lineBlur
        iosMotion: !appSettings.oldMacLyrics // macOS draws words as iOS does
        tvMotion: appSettings.tvLyrics
        lineScale: appSettings.lineScale
        enhancedLineContrast: appSettings.enhancedLineContrast
        lineFadeTransition: appSettings.lineFadeTransition
        fadeCompletedLines: appSettings.fadeCompletedLines
        accelerateFill: appSettings.accelerateFill
    }

    SmoothRect {
        id: cornerMask
        anchors.fill: parent
        radius: mini.cornerRadius
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    Shortcut {
        sequence: "Space"
        autoRepeat: false
        onActivated: if (mini.nowPlaying.controlsAvailable) mini.nowPlaying.togglePlay()
    }
    Component.onCompleted: {
        windowController.keepSquare(mini)
        requestActivate()
    }

    // Everything sits inside one item so that its HoverHandler still sees the
    // pointer over the slider, buttons and lyric lines.
    Item {
        anchors.fill: parent

        HoverHandler {
            id: pointer
            onHoveredChanged: if (hovered) mini.wake()
            onPointChanged: if (hovered) {
                mini.wake()
                mini.pointerMoved(point.position)
            }
        }

        // Moves the window once the pointer has really moved. Windows and Linux keep the
        // mouse for themselves from there on, and a plain press would never be let go.
        component MoveArea: MouseArea {
            property point from
            property bool moved: false
            onPressed: function (mouse) {
                from = mapToGlobal(mouse.x, mouse.y)
                moved = false
            }
            onPositionChanged: function (mouse) {
                if (!pressed)
                    return
                const at = mapToGlobal(mouse.x, mouse.y)
                if (moved) {
                    windowController.updateDrag(at)
                } else if (Math.hypot(at.x - from.x, at.y - from.y) > 5) {
                    moved = true
                    windowController.beginMove(mini, from)
                    windowController.updateDrag(at)
                }
            }
            onReleased: windowController.endDrag()
            onCanceled: windowController.endDrag()
        }

        // Drag anywhere that isn't a control. Below the content, so lyric lines
        // get their presses first.
        MoveArea {
            anchors.fill: parent
            onDoubleClicked: mini.expandRequested()
        }

        // All but the menu, whose glass bends what is in here.
        Item {
            id: stage
            anchors.fill: parent

            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: cornerMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                // What the glass of the controls bends.
                Item {
                    id: scene
                    anchors.fill: parent

                    // The cover's colours behind everything.
                    Item {
                        id: backdrop
                        anchors.fill: parent

                        Backdrop {
                            anchors.fill: parent
                            nowPlaying: mini.nowPlaying
                            theme: mini.theme
                            alwaysExciting: true
                            forcePortrait: true
                            // Apple's blur is meant for a full window; at that size it would
                            // smear this small one into a single colour.
                            blurRadius: 85 * height / 874
                            animatedFrame: animatedArtProvider ? animatedArtProvider.frameUrl : ""
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: "#59000000"
                        }
                    }

                    Item {
                        id: card
                        readonly property real edge: mini.width * (0.63 + 0.37 * mini.maxMix)
                        // The corners round out to the window's own as the cover reaches them.
                        readonly property real corner: mini.width * 0.032 * (1 - mini.maxMix)
                            + mini.cornerRadius * mini.maxMix
                        // Gives less the further it is pulled.
                        readonly property real aside: mini.width * 0.17 * (1 - Math.exp(-Math.abs(mini.pull) / (mini.width * 0.25)))
                            * (mini.pull < 0 ? -1 : 1)
                        x: (mini.width - edge) / 2 + aside
                        y: mini.width * 0.181 * (1 - mini.maxMix)
                        width: edge
                        height: edge
                        opacity: (1 - mini.lyricsMix) * (1 - mini.clockMix)
                        visible: opacity > 0.001
                        scale: 1 - 0.05 * mini.clockMix

                        SoftShadow {
                            anchors.fill: parent
                            radius: card.corner
                            offsetY: 8
                            blur: 28
                            color: Qt.rgba(0, 0, 0, 0.32 * (1 - mini.maxMix))
                        }

                        Item {
                            id: cardFace
                            anchors.fill: parent
                            layer.enabled: true
                            layer.smooth: true
                            layer.effect: ShaderEffect {
                                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                                property vector2d size: Qt.vector2d(Math.max(1, cardFace.width), Math.max(1, cardFace.height))
                                property real radius: card.corner
                                property real bleedProgress: 0
                                property real fadeX: 0
                                property real fadeStart: 0
                            }

                            CoverImage {
                                anchors.fill: parent
                                source: mini.nowPlaying.artwork
                                onLeaving: miniVideo.release()
                            }
                            HeldVideo { id: miniVideo; nowPlaying: mini.nowPlaying }
                            Loader {
                                anchors.fill: parent
                                active: hasMultimedia && (appSettings.animatedCovers || animatedArtProvider.custom)
                                    && miniVideo.url.length > 0
                                opacity: miniVideo.fade
                                sourceComponent: AnimatedArtworkLayer {
                                    videoUrl: miniVideo.url
                                    playing: mini.nowPlaying.playing
                                }
                            }
                            // The foot of the cover dims under the title and the bar.
                            Rectangle {
                                anchors.fill: parent
                                opacity: 1 - mini.maxMix
                                gradient: Gradient {
                                    GradientStop { position: 0.5; color: "#00000000" }
                                    GradientStop { position: 1.0; color: "#59000000" }
                                }
                            }
                        }

                        // A press resizes the cover; a drag moves the window.
                        MoveArea {
                            objectName: "miniCoverArea"
                            anchors.fill: parent
                            onClicked: if (!moved) mini.artMaximized = !mini.artMaximized
                        }
                    }

                    Item {
                        id: lyricsStage
                        anchors.fill: parent

                        Loader {
                            x: mini.inset
                            // Makes room for the title while the controls show.
                            y: mini.width * 0.1 * mini.reveal
                            width: mini.width - 2 * mini.inset
                            height: mini.height
                            active: mini.lyricsMix > 0
                            opacity: mini.lyricsMix * (1 - mini.clockMix)
                            scale: 0.92 + 0.08 * mini.lyricsMix
                            sourceComponent: LyricsColumn {
                                uiStyle: "phone_landscape"
                                maskStopsOverride: {
                                    const top = mini.width * (0.09 + 0.24 * mini.reveal)
                                    const foot = mini.height - 12 - mini.width * 0.3 * mini.reveal
                                    return Qt.vector4d(top, Math.max(top + 20, foot),
                                        Math.max(top + 40, foot + 40), mini.height - 12)
                                }
                                // Big enough to fill the window, still following the size setting.
                                shareOnHold: false
                                fontSizeOverride: Math.round(mini.width * 0.069 * appSettings.lyricsFontVh / 5.0)
                                nowPlaying: mini.nowPlaying
                                theme: mini.theme
                                engine: miniEngine
                                oldMacLook: appSettings.oldMacLyrics
                                windowWidth: mini.width
                                windowHeight: mini.height
                                showPronunciation: mini.showPronunciation
                                showTranslation: mini.showTranslation
                            }
                        }
                    }
                }
            }

            // Every edge and corner resizes, keeping the shape and pinning the
            // opposite side.
            component Grip: MouseArea {
                required property int edges
                property point from
                property rect was
                readonly property bool horizontal: (edges & (Qt.LeftEdge | Qt.RightEdge)) !== 0
                readonly property bool vertical: (edges & (Qt.TopEdge | Qt.BottomEdge)) !== 0
                z: horizontal && vertical ? 6 : 5
                preventStealing: true
                cursorShape: !vertical ? Qt.SizeHorCursor : !horizontal ? Qt.SizeVerCursor
                    : (edges === (Qt.TopEdge | Qt.LeftEdge) || edges === (Qt.BottomEdge | Qt.RightEdge))
                        ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                onPressed: function (mouse) {
                    from = mapToGlobal(mouse.x, mouse.y)
                    was = Qt.rect(mini.x, mini.y, mini.width, mini.height)
                }
                onPositionChanged: function (mouse) {
                    if (!pressed)
                        return
                    const at = mapToGlobal(mouse.x, mouse.y)
                    // Outward movement is positive on whichever side is held.
                    const dx = horizontal ? (edges & Qt.LeftEdge ? from.x - at.x : at.x - from.x) : 0
                    const dy = vertical ? (edges & Qt.TopEdge ? from.y - at.y : at.y - from.y) : 0
                    const delta = Math.abs(dx) > Math.abs(dy) ? dx : dy
                    mini.side = Math.round(Math.max(mini.minSide, Math.min(mini.maxSide, was.width + delta)))
                    mini.x = edges & Qt.LeftEdge ? was.x + was.width - mini.side : was.x
                    mini.y = edges & Qt.TopEdge ? was.y + was.height - mini.side : was.y
                }
            }
            Grip { edges: Qt.LeftEdge; width: 6; height: parent.height }
            Grip { edges: Qt.RightEdge; width: 6; height: parent.height; x: parent.width - width }
            Grip { edges: Qt.TopEdge; height: 6; width: parent.width }
            Grip { edges: Qt.BottomEdge; height: 6; width: parent.width; y: parent.height - height }
            Grip { edges: Qt.TopEdge | Qt.LeftEdge; width: mini.width * 0.075; height: width }
            Grip { edges: Qt.TopEdge | Qt.RightEdge; width: mini.width * 0.075; height: width; x: parent.width - width }
            Grip { edges: Qt.BottomEdge | Qt.LeftEdge; width: mini.width * 0.075; height: width; y: parent.height - height }
            Grip {
                edges: Qt.BottomEdge | Qt.RightEdge
                width: mini.width * 0.075
                height: width
                x: parent.width - width
                y: parent.height - height
            }

            WindowChrome {
                anchors.fill: parent
                window: mini
                appWindow: mini
                theme: mini.theme
                // Beside the note button, in line with it.
                trafficLightX: mini.width * 0.175
                trafficLightY: mini.width * 0.1 - 6
                // Out of a full cover's way until the pointer comes up for them.
                readonly property bool wanted: pointer.hovered && pointer.point.position.y < mini.width * 0.17
                property real call: wanted ? 1 : 0
                Behavior on call { NumberAnimation { duration: 200 } }
                opacity: Math.max(1 - mini.maxMix, call)
            }

            component TrackLabel: MarqueeLabel {
                x: mini.inset - inset
                width: mini.width - 2 * mini.inset + 2 * inset
                inset: 8
                height: Math.ceil(pixelSize * 1.35)
                fontFamily: mini.theme.fontFamily
                changeKey: mini.nowPlaying.title + "\n" + mini.nowPlaying.artist
                weight: Font.Medium
                layer.enabled: true
                layer.smooth: true
                layer.effect: ShaderEffect {
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                }
            }

            component Clock: NumericTextItem {
                width: 108
                height: implicitHeight
                animate: false
                countsDown: false
                color: "#99ffffff"
                fontFamily: mini.theme.fontFamily
                fontSize: mini.width * 0.03
                fontWeight: Font.Medium
                plusLighter: true
                dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0
            }

            // A round button that lights a disc behind itself when on or pointed at.
            component RoundButton: Item {
                id: round
                property url icon
                property bool on: false
                property bool disc: false
                property real strength: 0.45
                readonly property bool glassy: disc && appSettings.liquidGlass
                // A menu growing out of the button fades this; opacity keeps its own binding.
                property real morphAlpha: 1
                property real glyph: 0.46
                signal activated()
                width: mini.width * 0.115
                height: width
                Loader {
                    anchors.fill: parent
                    active: round.glassy
                    sourceComponent: GlassPillSurface {
                        backdropSource: scene
                        liquidGlass: true
                        dark: true
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: round.disc ? parent.width : mini.width * 0.088
                    height: width
                    radius: width / 2
                    color: round.on ? "#26ffffff" : roundMouse.containsMouse ? "#2bffffff"
                        : round.disc && !round.glassy ? "#1affffff" : "transparent"
                    Behavior on color { ColorAnimation { duration: 160 } }
                }
                Image {
                    anchors.centerIn: parent
                    width: round.width * round.glyph
                    height: width
                    source: round.icon
                    sourceSize: Qt.size(96, 96)
                    fillMode: Image.PreserveAspectFit
                    opacity: round.on ? 0.9 : round.strength
                    Behavior on opacity { NumberAnimation { duration: 160 } }
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                    }
                }
                MouseArea {
                    id: roundMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: round.activated()
                }
            }

            Item {
                anchors.fill: parent
                opacity: mini.chrome
                visible: opacity > 0.001
                enabled: opacity > 0.5 && !mini.artMaximized
                // They go out of focus as the cover grows over them.
                layer.enabled: mini.maxMix > 0
                layer.smooth: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blurMax: 24
                    blur: Math.min(1, mini.maxMix / 0.5)
                }

                // Back to the full player.
                RoundButton {
                    x: mini.width * 0.103 - width / 2
                    y: mini.width * 0.1 - height / 2
                    width: mini.width * 0.086
                    disc: true
                    glyph: 0.52
                    strength: 0.7
                    icon: "qrc:/icons/music-notes.svg"
                    onActivated: mini.expandRequested()
                }

                // Sources and mute, top right.
                Item {
                    id: topPill
                    width: mini.width * 0.18
                    height: mini.width * 0.085
                    x: mini.width * 0.931 - width
                    y: mini.width * 0.0575

                    GlassPillSurface {
                        anchors.fill: parent
                        backdropSource: scene
                        liquidGlass: appSettings.liquidGlass
                        dark: true
                    }
                    AirplayButton {
                        id: airplay
                        width: topPill.width / 2
                        height: topPill.height
                        iconSize: topPill.height * 0.46
                        sourcesSupported: Boolean(mini.nowPlaying.sourcesSupported)
                        onOpenSources: mini.sourcesRequested(airplay)
                    }
                    RoundButton {
                        x: topPill.width / 2 + (topPill.width / 2 - width) / 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: topPill.height * 0.9
                        // The speaker and its waves are separate pictures on one canvas.
                        Item {
                            id: speaker
                            readonly property bool muted: mini.nowPlaying.volume <= 0.001
                            width: topPill.height * 0.88
                            height: width * 40 / 43
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: -width * 0.08
                            opacity: 0.7
                            layer.enabled: true
                            layer.smooth: true
                            layer.effect: ShaderEffect {
                                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                            }
                            Repeater {
                                model: 3
                                Image {
                                    required property int index
                                    anchors.fill: parent
                                    source: "qrc:/icons/volume-max-" + (index + 1) + ".svg"
                                    sourceSize: Qt.size(129, 120)
                                    visible: index === 0 || !speaker.muted
                                }
                            }
                            Rectangle {
                                visible: speaker.muted
                                x: parent.width * 0.5 - width / 2
                                y: parent.height * 0.5 - height / 2
                                width: parent.width * 0.5
                                height: Math.max(1.2, parent.width * 0.045)
                                radius: height / 2
                                rotation: 45
                                antialiasing: true
                            }
                        }
                        onActivated: {
                            if (mini.nowPlaying.volume > 0.001) {
                                mini.volumeBeforeMute = mini.nowPlaying.volume
                                mini.nowPlaying.setVolume(0)
                            } else {
                                mini.nowPlaying.setVolume(mini.volumeBeforeMute)
                            }
                        }
                    }
                }

                // Rides down ahead of the cover's lower edge as it grows.
                Item {
                    width: parent.width
                    height: parent.height
                    y: mini.width * 0.6 * mini.maxMix

                    // Over the foot of the cover; moves up to head the lyrics.
                    TrackLabel {
                        id: titleLabel
                        width: mini.width * 0.68 + 2 * inset
                        badgeSize: mini.explicit ? 13 : 0
                        // Larger over the lyrics. It scales on the way and is set at its real
                        // size once there, so it stays sharp.
                        readonly property bool headed: mini.lyricsMix > 0.999
                        readonly property real grown: (0.061 + 0.011 * mini.lyricsMix) / (headed ? 0.072 : 0.061)
                        y: mini.width * (0.609 - 0.393 * mini.lyricsMix) - height / 2
                        transform: Scale {
                            origin.x: titleLabel.inset
                            origin.y: titleLabel.height / 2
                            xScale: titleLabel.grown
                            yScale: titleLabel.grown
                        }
                        text: mini.shownTitle
                        pixelSize: mini.width * (headed ? 0.072 : 0.061)
                        color: "#ffffff"
                        syncGroup: [artistLabel]
                    }

                    TrackLabel {
                        id: artistLabel
                        width: titleLabel.width
                        y: mini.width * (0.669 - 0.386 * mini.lyricsMix) - height / 2
                        text: mini.shownArtist
                        pixelSize: mini.width * 0.041
                        weight: Font.Normal
                        color: "#99ffffff"
                        syncGroup: [titleLabel]
                    }

                    // A light disc with the dots cut dark.
                    Item {
                        id: moreButton
                        property real morphAlpha: 1
                        x: mini.width * 0.888 - width / 2
                        y: mini.width * 0.63 - height / 2
                        width: mini.width * 0.049
                        height: width
                        opacity: (1 - mini.lyricsMix) * morphAlpha
                        visible: opacity > 0.001
                        scale: moreMouse.pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: 120 } }
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: moreMouse.containsMouse ? "#e6ffffff" : "#c4ffffff"
                            antialiasing: true
                            Behavior on color { ColorAnimation { duration: 160 } }
                        }
                        Row {
                            anchors.centerIn: parent
                            spacing: moreButton.width * 0.085
                            Repeater {
                                model: 3
                                Rectangle {
                                    width: moreButton.width * 0.14
                                    height: width
                                    radius: width / 2
                                    color: "#cc000000"
                                    antialiasing: true
                                }
                            }
                        }
                        MouseArea {
                            id: moreMouse
                            anchors.fill: parent
                            anchors.margins: -mini.width * 0.022
                            hoverEnabled: true
                            onClicked: mini.showMenu(moreButton, mini.menuItems())
                        }
                    }

                    ProgressBar {
                        id: progressBar
                        x: mini.inset
                        y: mini.width * 0.738 - height / 2
                        width: mini.width - 2 * mini.inset
                        theme: mini.theme
                        visualHeight: mini.width * 0.0115
                        opacity: 1 - mini.lyricsMix
                        visible: opacity > 0.001
                        enabled: mini.nowPlaying.duration > 0
                        progress: mini.nowPlaying.duration > 0 ? mini.position / mini.nowPlaying.duration : 0
                        onSeekRequested: function (fraction) {
                            mini.position = fraction * mini.nowPlaying.duration
                            mini.nowPlaying.seek(mini.position)
                        }
                    }

                    Clock {
                        x: progressBar.x
                        y: mini.width * 0.78 - height / 2
                        opacity: progressBar.opacity
                        visible: progressBar.visible
                        trailingAnchor: false
                        text: mini.theme.formatTime(mini.position)
                    }

                    Clock {
                        x: progressBar.x + progressBar.width - width
                        y: mini.width * 0.78 - height / 2
                        opacity: progressBar.opacity
                        visible: progressBar.visible
                        trailingAnchor: true
                        text: "-" + mini.theme.formatTime(Math.max(0, mini.nowPlaying.duration - mini.position))
                    }

                    RoundButton {
                        x: mini.width * 0.12 - width / 2
                        y: mini.width * 0.871 - height / 2
                        on: mini.lyricsOn
                        enabled: mini.lyricsAvailable
                        opacity: mini.lyricsAvailable ? 1 : 0.4
                        icon: mini.lyricsOn ? "qrc:/icons/lyrics-lit.svg" : "qrc:/shared/icons/lyricsoff.svg"
                        onActivated: mini.lyricsWanted = !mini.lyricsWanted
                    }

                    TransportControls {
                        x: mini.width * 0.185
                        y: mini.width * 0.871 - height / 2
                        width: mini.width * 0.63
                        nowPlaying: mini.nowPlaying
                        theme: mini.theme
                        uiStyle: "phone_landscape"
                        windowHeight: 600
                        playerSize: mini.width * 0.158
                        gap: mini.width * 0.062
                        playButtonSize: mini.width * 0.15
                    }

                    // Where HomeView has its queue, which no player here tells us about. The
                    // same menu as the dots, and the only way to it over the lyrics.
                    RoundButton {
                        id: listButton
                        x: mini.width * 0.892 - width / 2
                        y: mini.width * 0.871 - height / 2
                        glyph: 0.42
                        icon: "qrc:/icons/ios-queue.svg"
                        opacity: morphAlpha
                        onActivated: mini.showMenu(listButton, mini.menuItems())
                    }
                }
            }
        }

        // What a skip will do, in the space the cover leaves.
        Item {
            id: skipHint
            readonly property bool forward: mini.pull < 0
            readonly property real share: Math.min(1, Math.abs(mini.pull) / mini.pullLimit)
            width: mini.width * 0.075
            height: width
            x: forward ? mini.width * 0.91 - width / 2 : mini.width * 0.09 - width / 2
            y: mini.width * 0.44 - height / 2
            rotation: forward ? 0 : 180
            Repeater {
                model: 2
                Image {
                    required property int index
                    x: index * skipHint.width / 2
                    width: skipHint.width / 2
                    height: skipHint.height
                    source: "qrc:/icons/skip-arrow.svg"
                    sourceSize: Qt.size(96, 128)
                    fillMode: Image.PreserveAspectFit
                }
            }
            opacity: mini.pullReady ? 0.95 : share * 0.45
            scale: mini.pullReady ? 1.15 : 0.8 + 0.2 * share
            visible: opacity > 0.001 && mini.lyricsMix < 0.5
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutBack } }
            layer.enabled: visible
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        // The volume, between the two groups of buttons while it changes.
        Item {
            width: mini.width * 0.46
            height: mini.width * 0.085
            x: mini.width * (0.4485 + 0.0515 * mini.maxMix) - width / 2
            y: mini.width * 0.0575
            opacity: mini.volumeShown ? 1 : 0
            visible: opacity > 0.001
            scale: 0.94 + 0.06 * opacity
            Behavior on opacity { NumberAnimation { duration: mini.volumeShown ? 140 : 320; easing.type: Easing.InOutQuad } }
            GlassPillSurface {
                anchors.fill: parent
                backdropSource: scene
                liquidGlass: appSettings.liquidGlass
                dark: true
            }
            Item {
                anchors.fill: parent
                anchors.leftMargin: parent.height * 0.2
                anchors.rightMargin: parent.height * 0.5
                Image {
                    id: volumeIcon
                    height: parent.height * 0.88
                    width: height * 43 / 40
                    anchors.verticalCenter: parent.verticalCenter
                    source: "qrc:/icons/volume-max-1.svg"
                    sourceSize: Qt.size(129, 120)
                    opacity: 0.8
                }
                Rectangle {
                    id: volumeTrack
                    anchors.left: volumeIcon.right
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: mini.width * 0.014
                    radius: height / 2
                    color: "#38ffffff"
                    Rectangle {
                        width: Math.max(parent.height, parent.width * mini.volumeGoal)
                        height: parent.height
                        radius: height / 2
                        color: "#e6ffffff"
                        visible: mini.volumeGoal > 0
                    }
                }
            }
        }

        // The clock.
        Item {
            id: clockFace
            anchors.fill: parent
            opacity: mini.clockMix
            visible: opacity > 0.001
            scale: 1.04 - 0.04 * mini.clockMix
            property date now: new Date()
            onVisibleChanged: if (visible) now = new Date()
            Timer {
                interval: 1000
                repeat: true
                running: clockFace.visible
                onTriggered: {
                    const next = new Date()
                    if (next.getMinutes() !== clockFace.now.getMinutes())
                        clockFace.now = next
                }
            }

            component Caption: Text {
                width: mini.width * 0.82
                x: mini.inset
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: "#99ffffff"
                font.family: mini.theme.fontFamily
                layer.enabled: visible
                layer.smooth: true
                layer.effect: ShaderEffect {
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                }
            }
            Caption {
                y: mini.width * 0.3 - height / 2
                text: clockFace.now.toLocaleDateString(Qt.locale(), "dddd, d MMMM")
                font.pixelSize: mini.width * 0.05
                font.weight: Font.Medium
            }
            ClockDigits {
                id: clockDigits
                // The time without AM or PM, as on a lock screen.
                readonly property string next: {
                    const full = clockFace.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                    const found = full.match(/[0-9]+[:.][0-9]+/)
                    return found ? found[0] : full
                }
                onNextChanged: text = next
                Component.onCompleted: text = next
                width: mini.width
                x: (mini.width - contentWidth) / 2
                // Keeps to the middle as the digits change width.
                Behavior on x { enabled: clockDigits.animate; NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                y: mini.width * 0.475 - height / 2
                countsDown: false
                animate: clockFace.opacity > 0.99
                fontSize: mini.width * 0.27
                dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0
            }
            Caption {
                y: mini.width * 0.871 - height / 2
                visible: mini.shownTitle.length > 0
                text: mini.shownArtist.length ? mini.shownTitle + " \u00b7 " + mini.shownArtist : mini.shownTitle
                font.pixelSize: mini.width * 0.038
            }
        }

        // Takes scrolling only; presses and hovering go through to what is below.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.NoButton
            enabled: mini.lyricsMix < 0.5 && !menu.isOpen
            onEnabledChanged: if (!enabled) mini.endSwipe(false)
            onWheel: function (wheel) {
                mini.wake()
                mini.clockOn = false
                const natural = wheel.inverted ? 1 : -1
                if (wheel.phase === Qt.NoScrollPhase)
                    mini.nudgeVolume(-natural * wheel.angleDelta.y / 120 * 0.04)
                else
                    mini.swipe(wheel.phase, natural * wheel.pixelDelta.x, natural * wheel.pixelDelta.y)
            }
        }

        MenuView {
            id: menu
            anchors.fill: parent
            theme: mini.theme
            backdropSource: stage
            liquidGlass: appSettings.liquidGlass
            z: 20
        }
    }
}
