pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Effects
import YourLyrics 1.0
import "../player"

// macOS lock screen "Now Playing" card. The window's view is embedded by
// lockScreenHost in a native panel that sits above the lock screen and blurs
// the wallpaper behind it; this file only draws the content on top.
// Layout follows the system lock screen card; positions are in card points.
Window {
    id: win

    required property var nowPlaying
    required property var theme

    readonly property real cornerRadius: 28
    readonly property bool hasTrack: nowPlaying.duration > 0 && nowPlaying.title.length > 0
    readonly property bool shouldShow: hasTrack && (lockScreenHost.locked || lockScreenHost.preview)

    // Rows (vertical centers)
    readonly property real headerY: 52
    readonly property real progressY: 106
    readonly property real controlsY: 150
    // One inset on every side, so everything lines up and centres.
    readonly property real pad: 20
    // Gap between the progress bar and each time label.
    readonly property real timeGap: 10

    width: 372
    height: 183
    visible: false
    color: "transparent"
    title: "yourLyrics Lock Screen"
    x: 0
    y: 0
    // SubWindow: Qt keeps only the NSView and lets lockScreenHost own the
    // NSWindow; a plain top-level window would be pulled back into Qt's own.
    flags: Qt.SubWindow | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

    onShouldShowChanged: {
        if (!shouldShow)
            resetExpanded()
        lockScreenHost.setShown(win, shouldShow)
    }
    onWidthChanged: lockScreenHost.reposition(win)
    onHeightChanged: lockScreenHost.reposition(win)

    Component.onCompleted: {
        lockScreenHost.attach(win, cornerRadius)
        win.visible = true
        lockScreenHost.setShown(win, shouldShow)
    }
    Component.onDestruction: lockScreenHost.detach(win)

    // ---- Expanded artwork (tap the cover), timed after the iOS lock screen ----
    // Opening: the small cover fades out and the big one eases in while the
    // title / artist glide to the centre; closing runs it back. The cover is a cached
    // layer, so each frame only re-composites its texture on the GPU.
    // The stage window only goes on screen when the cover is tapped, so the
    // open animation waits for its first rendered frame (pendingOpen);
    // started earlier, it would run before anything is drawn.
    property bool expanded: false
    property bool stageHeld: false  // keeps the stage up until closing finishes
    property bool pendingOpen: false
    property real metaCenter: 0     // 0 = beside the cover, 1 = centred
    readonly property bool stageActive: shouldShow && (expanded || stageHeld)

    onStageActiveChanged: lockScreenHost.setShown(stage, stageActive)
    onExpandedChanged: {
        if (expanded) {
            closeAnim.stop()
            if (bigArt.opacity < 0.01) {
                // Fresh open: ~65 % size, a little low (3 % of the screen).
                bigArt.scale = 0.65
                bigLift.y = stage.height * 0.03
            }
            stageHeld = true
            pendingOpen = true
            openFallback.restart()
        } else {
            pendingOpen = false
            openAnim.stop()
            closeAnim.restart()
        }
    }

    function startOpen() {
        if (!pendingOpen)
            return
        pendingOpen = false
        openFallback.stop()
        openAnim.restart()
    }
    // In case the stage never reports a frame (it should within one).
    Timer { id: openFallback; interval: 120; onTriggered: win.startOpen() }

    function resetExpanded() {
        pendingOpen = false
        openAnim.stop()
        closeAnim.stop()
        expanded = false
        stageHeld = false
        metaCenter = 0
        bigArt.opacity = 0
        bigArt.scale = 0.65
        bigLift.y = stage.height * 0.03
        artFrame.opacity = 1
    }

    // Timings measured from the iOS recording (33 ms frames).
    // Open: no spring. The big cover appears where it ends up, at ~65 % size,
    // a little low and see-through, and eases out to full size in ~400 ms;
    // it is opaque after ~150 ms. The small cover fades in ~120 ms and the
    // title / artist slide to the centre in ~200 ms.
    ParallelAnimation {
        id: openAnim
        NumberAnimation { target: artFrame; property: "opacity"; to: 0; duration: 120; easing.type: Easing.OutCubic }
        NumberAnimation { target: win; property: "metaCenter"; to: 1; duration: 200; easing.type: Easing.OutCubic }
        SequentialAnimation {
            PauseAnimation { duration: 60 }
            ParallelAnimation {
                NumberAnimation { target: bigArt; property: "scale"; to: 1; duration: 400; easing.type: Easing.OutCubic }
                NumberAnimation { target: bigLift; property: "y"; to: 0; duration: 400; easing.type: Easing.OutCubic }
                NumberAnimation { target: bigArt; property: "opacity"; to: 1; duration: 150; easing.type: Easing.OutQuad }
            }
        }
    }

    // Close: the cover shrinks to ~70 %, drifts up a touch and fades out in
    // ~220 ms; the small cover is back from ~60 ms and the title slides home.
    ParallelAnimation {
        id: closeAnim
        NumberAnimation { target: bigArt; property: "scale"; to: 0.7; duration: 220; easing.type: Easing.InOutQuad }
        NumberAnimation { target: bigLift; property: "y"; to: -10; duration: 220; easing.type: Easing.InOutQuad }
        NumberAnimation { target: bigArt; property: "opacity"; to: 0; duration: 200; easing.type: Easing.InQuad }
        NumberAnimation { target: win; property: "metaCenter"; to: 0; duration: 200; easing.type: Easing.InOutCubic }
        SequentialAnimation {
            PauseAnimation { duration: 60 }
            NumberAnimation { target: artFrame; property: "opacity"; to: 1; duration: 120; easing.type: Easing.OutCubic }
        }
        onFinished: if (!win.expanded) win.stageHeld = false
    }

    // Full-screen, click-to-collapse layer just below the card holding the
    // big cover above it. The lock screen itself stays visible around it.
    Window {
        id: stage
        transientParent: null
        x: 0
        y: 0
        width: Math.max(1, lockScreenHost.screenSize.width)
        height: Math.max(1, lockScreenHost.screenSize.height)
        visible: false
        color: "transparent"
        title: "yourLyrics Lock Screen Stage"
        flags: Qt.SubWindow | Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus

        readonly property real cardTop: height * lockScreenHost.cardBottom - win.height
        readonly property real artSize: Math.min(win.width + 40, cardTop - 28 - 300)

        Component.onCompleted: {
            lockScreenHost.attachStage(stage)
            stage.visible = true
            lockScreenHost.setShown(stage, win.stageActive)
        }
        Component.onDestruction: lockScreenHost.detach(stage)
        onFrameSwapped: if (win.pendingOpen) win.startOpen()

        Item {
            id: bigArt
            width: stage.artSize
            height: stage.artSize
            x: (stage.width - width) / 2
            y: stage.cardTop - 28 - height
            transformOrigin: Item.Center
            scale: 0.65
            opacity: 0
            visible: win.stageActive

            Item {
                id: bigLift
                width: parent.width
                height: parent.height
                y: stage.height * 0.03

                Rectangle {
                    id: bigArtMask
                    anchors.fill: parent
                    radius: 14
                    antialiasing: true
                    visible: false
                    layer.enabled: true
                }

                Image {
                    anchors.fill: parent
                    source: art.source
                    fillMode: Image.PreserveAspectCrop
                    sourceSize: Qt.size(1024, 1024)
                    smooth: true
                    asynchronous: true
                    // Rendered once into a texture; the animation only moves,
                    // scales and fades that texture.
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: bigArtMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                }
            }
        }

        // Tap anywhere to collapse.
        MouseArea {
            anchors.fill: parent
            enabled: win.expanded
            onClicked: win.expanded = false
        }
    }

    // The native blur is desaturated but untinted; darken it like the iOS
    // card so it stays see-through, then a soft sheen and edge highlight.
    Rectangle {
        anchors.fill: parent
        radius: win.cornerRadius
        color: Qt.rgba(0, 0, 0, 0.22)
        antialiasing: true
    }
    Rectangle {
        anchors.fill: parent
        radius: win.cornerRadius
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.05) }
            GradientStop { position: 1.0; color: Qt.rgba(1, 1, 1, 0.0) }
        }
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.08)
        antialiasing: true
    }

    // ---- Header: artwork, title / artist, level meter ----
    Rectangle {
        id: artFrame
        x: win.pad
        y: win.headerY - height / 2
        width: 64
        height: 64
        radius: 9
        color: Qt.rgba(1, 1, 1, 0.12)
        antialiasing: true

        MouseArea {
            anchors.fill: parent
            anchors.margins: -4
            onClicked: win.expanded = !win.expanded
        }

        Rectangle {
            id: artMask
            anchors.fill: parent
            radius: artFrame.radius
            antialiasing: true
            visible: false
            layer.enabled: true
        }

        Image {
            id: art
            anchors.fill: parent
            property bool failed: false
            source: (!failed && win.nowPlaying.artwork.length) ? win.nowPlaying.artwork : "qrc:/shared/fallback.png"
            onStatusChanged: if (status === Image.Error && win.nowPlaying.artwork.length) failed = true
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(192, 192)
            smooth: true
            asynchronous: true
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: artMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
            Connections {
                target: win.nowPlaying
                function onTrackChanged() { art.failed = false }
            }
        }
    }

    // Title / artist: the player's own marquee labels, same weight, colours
    // and plus-lighter blend as the main UI.
    readonly property real metaX: artFrame.x + artFrame.width + 18
    readonly property real metaW: meter.x - 12 - metaX
    // Left edge for a label of the given width: beside the cover, or centred
    // in the card while expanded.
    function metaLeft(w) {
        const centred = (win.width - w) / 2
        return metaX + (centred - metaX) * metaCenter
    }
    readonly property real titleSize: 17
    readonly property real artistSize: 15

    MarqueeLabel {
        id: titleLabel
        x: win.metaLeft(width)
        y: win.headerY - height + 2
        width: Math.min(textWidth + 1, win.metaW)
        height: Math.ceil(win.titleSize * 1.35)
        text: win.nowPlaying.title
        fontFamily: win.theme.fontFamily
        pixelSize: win.titleSize
        weight: Font.Medium
        color: "#ffffff"
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Screen.devicePixelRatio)),
            Math.max(1, Math.ceil(height * Screen.devicePixelRatio)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    MarqueeLabel {
        id: artistLabel
        x: win.metaLeft(width)
        y: win.headerY + 1
        width: Math.min(textWidth + 1, win.metaW)
        height: Math.ceil(win.artistSize * 1.35)
        text: win.nowPlaying.artist
        fontFamily: win.theme.fontFamily
        pixelSize: win.artistSize
        weight: Font.Medium
        color: "#66ffffff"
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Screen.devicePixelRatio)),
            Math.max(1, Math.ceil(height * Screen.devicePixelRatio)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    // Little animated level meter, still while paused.
    Row {
        id: meter
        anchors.right: parent.right
        anchors.rightMargin: win.pad
        anchors.verticalCenter: artFrame.verticalCenter
        spacing: 2.5
        Repeater {
            model: [0.45, 0.8, 1.0, 0.65, 0.4]
            delegate: Rectangle {
                id: bar
                required property real modelData
                required property int index
                property real level: modelData
                width: 2.5
                height: 5 + 12 * level
                radius: 1.25
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(1, 1, 1, 0.8)
                SequentialAnimation on level {
                    running: win.shouldShow && win.nowPlaying.playing
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.15 + Math.random() * 0.3; duration: 260 + bar.index * 55; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.6 + Math.random() * 0.4; duration: 300 + bar.index * 40; easing.type: Easing.InOutSine }
                }
            }
        }
    }

    // ---- Progress: the player's own bar, clocks on either side ----
    readonly property real displayedPosition: progressBar.dragging
        ? progressBar.dragFraction * nowPlaying.duration
        : nowPlaying.position
    readonly property real timeSize: 11

    NumericTextItem {
        id: elapsedClock
        x: win.pad
        y: win.progressY - height / 2
        width: 100
        height: implicitHeight
        text: win.theme.formatTime(win.displayedPosition)
        animate: false
        countsDown: false
        trailingAnchor: false
        // Same plus-lighter blend and opacity as the player's clocks, which
        // match the progress bar track.
        color: "#3effffff"
        fontFamily: win.theme.fontFamily
        fontSize: win.timeSize
        fontWeight: Font.Normal
        plusLighter: true
        stiffness: 210
        damping: 20.8
        staggerMs: 10
        dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0
    }

    NumericTextItem {
        id: remainingClock
        x: win.width - win.pad - width
        y: win.progressY - height / 2
        width: 100
        height: implicitHeight
        text: "-" + win.theme.formatTime(Math.max(0, win.nowPlaying.duration - win.displayedPosition))
        animate: false
        countsDown: false
        trailingAnchor: true
        // Same plus-lighter blend and opacity as the player's clocks, which
        // match the progress bar track.
        color: "#3effffff"
        fontFamily: win.theme.fontFamily
        fontSize: win.timeSize
        fontWeight: Font.Normal
        plusLighter: true
        stiffness: 210
        damping: 20.8
        staggerMs: 10
        dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0
    }

    Connections {
        target: win.nowPlaying
        function onTrackChanged() {
            elapsedClock.snapText(win.theme.formatTime(win.displayedPosition), win.displayedPosition)
            const rem = Math.max(0, win.nowPlaying.duration - win.displayedPosition)
            remainingClock.snapText("-" + win.theme.formatTime(rem), -rem)
        }
    }

    ProgressBar {
        id: progressBar
        // Same gap to each time label, whatever their widths.
        x: win.pad + elapsedClock.contentWidth + win.timeGap
        width: win.width - win.pad - remainingClock.contentWidth - win.timeGap - x
        y: win.progressY - height / 2
        visualHeight: 7
        theme: win.theme
        enabled: win.nowPlaying.duration > 0 && win.nowPlaying.controlsAvailable
        progress: win.nowPlaying.duration > 0
                  ? win.nowPlaying.position / win.nowPlaying.duration : 0
        onSeekRequested: function (fraction) {
            win.nowPlaying.seek(fraction * win.nowPlaying.duration)
        }
        onDraggingChanged: {
            elapsedClock.animate = dragging
            remainingClock.animate = dragging
        }
    }

    // ---- Transport: the player's own controls, spread evenly like the
    // system card (five slots, shuffle and repeat in the outer ones) ----
    TransportControls {
        id: transport
        readonly property real slot: 61
        // Outer buttons sit 0.18 * auxSize outside the row's edges.
        x: win.width / 2 - width / 2
        width: slot * 4 + auxSize * 0.36
        y: win.controlsY - height / 2
        nowPlaying: win.nowPlaying
        theme: win.theme
        uiStyle: "macos"
        windowWidth: win.width
        windowHeight: win.height
        // Icons are a fixed share of each button: skip ~28 wide,
        // play/pause ~31, shuffle ~23.
        playerSize: 62
        playButtonSize: 56
        auxSize: 48
        gap: slot - (playerSize + playButtonSize) / 2
    }
}
