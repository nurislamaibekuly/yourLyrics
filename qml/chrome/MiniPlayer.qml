pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import QtCore
import QtQuick.Effects
import YourLyrics 1.0
import "../ui"
import "../player"
import "../lyrics"

// Small always-on-top player, assembled from the full player's own parts:
// window buttons, lyrics pill, track labels, progress bar, transport controls,
// and the backdrop and lyrics view. Controls hide when the pointer rests.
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

    // Without this a nested Window stays hidden while the main window is.
    transientParent: null
    // Resizable from every edge and corner, between these limits.
    readonly property real minSide: 300
    readonly property real maxSide: 560
    property real side: 340
    Settings {
        category: "miniPlayer"
        property alias side: mini.side
    }
    width: side
    minimumWidth: minSide
    maximumWidth: maxSide
    // Lyrics need more room than the artwork-only square.
    height: Math.round(side + 180 * lyricsMix)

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
    readonly property bool overControls: pointer.point.position.y >= titleLabel.y - 8
        || (pointer.point.position.y < 60 && pointer.point.position.x > width - 70)
    readonly property bool controlsShown: (pointer.hovered && (awake || overControls))
        || progressBar.dragging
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
    readonly property real inset: 18
    // The controls below are laid out for the 340px square and stick to the bottom.
    readonly property real bottomShift: height - 340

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
        iosMotion: appSettings.iosLyrics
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
        radius: mini.theme.windowRadius
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    Shortcut {
        sequence: "Space"
        autoRepeat: false
        onActivated: if (mini.nowPlaying.controlsAvailable) mini.nowPlaying.togglePlay()
    }
    Component.onCompleted: requestActivate()

    // Everything sits inside one item so that its HoverHandler still sees the
    // pointer over the slider, buttons and lyric lines.
    Item {
        anchors.fill: parent

        HoverHandler {
            id: pointer
            onHoveredChanged: if (hovered) mini.wake()
            onPointChanged: if (hovered) mini.wake()
        }

        // Drag anywhere that isn't a control. Below the content, so lyric lines
        // get their presses first.
        MouseArea {
            anchors.fill: parent
            onPressed: function (mouse) { windowController.beginMove(mini, mapToGlobal(mouse.x, mouse.y)) }
            onPositionChanged: function (mouse) { if (pressed) windowController.updateDrag(mapToGlobal(mouse.x, mouse.y)) }
            onReleased: windowController.endDrag()
            onCanceled: windowController.endDrag()
            onDoubleClicked: mini.expandRequested()
        }

        Item {
            anchors.fill: parent
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: cornerMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            // Artwork (or the animated cover) with the progressive blur; also
            // what the glass pill refracts.
            Item {
                id: backdrop
                anchors.fill: parent

                Item {
                    id: artwork
                    anchors.fill: parent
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
                }

                ProgressiveBlur {
                    anchors.fill: parent
                    sourceItem: artwork
                    strength: mini.reveal
                }

                Loader {
                    anchors.fill: parent
                    active: mini.lyricsMix > 0
                    opacity: mini.lyricsMix
                    sourceComponent: Backdrop {
                        nowPlaying: mini.nowPlaying
                        theme: mini.theme
                        drivesLoudness: false
                        animatedFrame: animatedArtProvider ? animatedArtProvider.frameUrl : ""
                    }
                }
            }

            Item {
                id: lyricsStage
                anchors.fill: parent

                Loader {
                    x: mini.inset
                    // One size whether the controls show or not; only the fade moves.
                    width: mini.width - 2 * mini.inset
                    height: mini.height
                    active: mini.lyricsMix > 0
                    opacity: mini.lyricsMix
                    scale: 0.92 + 0.08 * mini.lyricsMix
                    sourceComponent: LyricsColumn {
                        uiStyle: "phone_landscape"
                        // Runs to the bottom edge; the blur below handles the controls.
                        maskStopsOverride: Qt.vector4d(40 + 30 * mini.reveal,
                            mini.height - 72, mini.height - 12, mini.height - 12)
                        // Big enough to fill the window, still following the size setting.
                        shareOnHold: false
                        fontSizeOverride: Math.round(width * 0.105 * appSettings.lyricsFontVh / 5.0)
                        nowPlaying: mini.nowPlaying
                        theme: mini.theme
                        engine: miniEngine
                        windowWidth: mini.width
                        windowHeight: mini.height
                        showPronunciation: mini.showPronunciation
                        showTranslation: mini.showTranslation
                    }
                }
            }

            // With the controls up, lines soften and dim as they pass behind them.
            ProgressiveBlur {
                anchors.fill: parent
                visible: mini.lyricsMix > 0
                sourceItem: lyricsStage
                strength: mini.reveal
                rampStart: (titleLabel.y - 150) / mini.height
                rampEnd: (titleLabel.y + 40) / mini.height
                dim: 0
                dimEnd: rampEnd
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
                mini.y = edges & Qt.TopEdge
                    ? was.y + was.height - Math.round(mini.side + 180 * mini.lyricsMix) : was.y
            }
        }
        Grip { edges: Qt.LeftEdge; width: 6; height: parent.height }
        Grip { edges: Qt.RightEdge; width: 6; height: parent.height; x: parent.width - width }
        Grip { edges: Qt.TopEdge; height: 6; width: parent.width }
        Grip { edges: Qt.BottomEdge; height: 6; width: parent.width; y: parent.height - height }
        Grip { edges: Qt.TopEdge | Qt.LeftEdge; width: 14; height: 14 }
        Grip { edges: Qt.TopEdge | Qt.RightEdge; width: 14; height: 14; x: parent.width - width }
        Grip { edges: Qt.BottomEdge | Qt.LeftEdge; width: 14; height: 14; y: parent.height - height }
        Grip {
            edges: Qt.BottomEdge | Qt.RightEdge
            width: 18
            height: 18
            x: parent.width - width
            y: parent.height - height
        }

        WindowChrome {
            anchors.fill: parent
            window: mini
            appWindow: mini
            theme: mini.theme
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
            color: "#66ffffff"
            fontFamily: mini.theme.fontFamily
            fontSize: 11
            fontWeight: Font.Normal
            plusLighter: true
            dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0
        }

        Item {
            anchors.fill: parent
            opacity: mini.reveal
            visible: opacity > 0.001
            enabled: mini.controlsShown

            LyricsPill {
                anchors.right: parent.right
                anchors.rightMargin: 10
                y: 10
                backdropSource: backdrop
                liquidGlass: appSettings.liquidGlass
                theme: mini.theme
                windowHeight: 900
                translationButtonVisible: false
                lyricsVisible: mini.lyricsOn
                lyricsAvailable: mini.lyricsAvailable
                onToggleLyrics: mini.lyricsWanted = !mini.lyricsWanted
            }

            TrackLabel {
                id: titleLabel
                badgeSize: mini.explicit ? 13 : 0
                y: 208 + mini.bottomShift
                text: mini.shownTitle
                pixelSize: 16
                color: "#ffffff"
                syncGroup: [artistLabel]
            }

            TrackLabel {
                id: artistLabel
                y: titleLabel.y + titleLabel.height
                text: mini.shownArtist
                pixelSize: 14
                color: "#66ffffff"
                syncGroup: [titleLabel]
            }

            ProgressBar {
                id: progressBar
                x: mini.inset
                y: 248 + mini.bottomShift
                width: mini.width - 2 * mini.inset
                theme: mini.theme
                visualHeight: 6
                enabled: mini.nowPlaying.duration > 0
                progress: mini.nowPlaying.duration > 0 ? mini.position / mini.nowPlaying.duration : 0
                onSeekRequested: function (fraction) {
                    mini.position = fraction * mini.nowPlaying.duration
                    mini.nowPlaying.seek(mini.position)
                }
            }

            Clock {
                x: progressBar.x
                y: 272 + mini.bottomShift - verticalPad
                trailingAnchor: false
                text: mini.theme.formatTime(mini.position)
            }

            Clock {
                x: progressBar.x + progressBar.width - width
                y: 272 + mini.bottomShift - verticalPad
                trailingAnchor: true
                text: "-" + mini.theme.formatTime(Math.max(0, mini.nowPlaying.duration - mini.position))
            }

            TransportControls {
                x: mini.inset
                y: 286 + mini.bottomShift
                width: mini.width - 2 * mini.inset
                nowPlaying: mini.nowPlaying
                theme: mini.theme
                windowHeight: 600
            }
        }
    }
}
