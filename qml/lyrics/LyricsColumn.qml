pragma ComponentBehavior: Bound

import QtQuick
import YourLyrics 1.0
import "../ui"

// Word-by-word GPU lyrics view:
// C++ LyricLineItem (Retina glyph atlas + single-draw-call Metal karaoke sweep,
// whole-word lift spring, per-glyph emphasis stagger/scale/spread/glow, RTL &
// duet alignment) + C++ LyricsSpringEngine (exact timeline, 1s lead, dynamic
// lineSpringParams, 50ms wave cascade stagger, interlude breathing dots) +
// true 2-pass separable Gaussian line blur + hardware plus-lighter mask pass.
Item {
    id: root

    required property var nowPlaying
    required property var theme
    property string uiStyle: "macos"
    property bool controlsIdle: false
    // How far the controls have left, when the host moves them on a spring.
    property real idleProgress: -1
    // iPhone landscape beside the player: Apple's point in this window, and where the
    // current line's top rests. Hosts with their own layout leave the second at 0.
    property real phoneUnit: 1
    property real phoneAnchor: 0
    property real windowWidth: 1335
    property real windowHeight: 935
    property bool showPronunciation: false
    property bool showTranslation: false
    // Overridable for standalone previews (HelloSetup) that run their own
    // engine instance with settings that are not saved yet.
    property var engine: lyricsEngine
    property int fontWeight: appSettings.lyricsWeight
    // iPhone layouts set text and break Japanese lines as iOS does.
    readonly property bool phoneText: uiStyle === "ios" || uiStyle === "phone_landscape"
    property bool useLineBlur: appSettings.lineBlur
    readonly property string themeFontFamily: theme.fontFamily
    onFontWeightChanged: scheduleLayout()
    onThemeFontFamilyChanged: scheduleLayout()
    readonly property bool swapPronunciation: appSettings.swapPronunciation

    signal shareLyricRequested(int lineIndex, var sourceGeom)
    // Scrolled on purpose, and which way: on to later lines, or back.
    signal scrolled(bool forward)
    // A tap beside the lyrics, or where the controls were, while those are away.
    signal controlsRequested()
    readonly property bool phoneStyle: uiStyle === "ios" || uiStyle === "phone_landscape"
    property real controlsTop: height
    property real sideRoom: 0

    // The lines on screen. A song's old lines leave before the next ones come in.
    property var lines: []
    readonly property var incomingLines: nowPlaying.lyrics
    property bool leaving: false
    property real leave: 0
    // Seconds since the lines came in, up to enterLength; each line rises in its turn.
    readonly property real enterLength: 1.5
    property real waveSeed: 0
    property real enter: enterLength

    function takeLines() {
        leaving = false
        leave = 0
        const count = incomingLines ? incomingLines.length : 0
        enterAnim.stop()
        enter = count > 0 ? 0 : enterLength
        waveSeed = Math.random() * 40
        lines = incomingLines || []
        if (count > 0)
            enterAnim.start()
    }
    onIncomingLinesChanged: {
        if (leaving)
            return // the newest lines are taken when the old ones are gone
        if (lines && lines.length > 0 && visible) {
            leaving = true
            enterAnim.stop()
            enter = enterLength
            waveSeed = Math.random() * 40
            leaveAnim.restart()
        } else {
            takeLines()
        }
    }
    NumberAnimation {
        id: leaveAnim
        target: root
        property: "leave"
        from: 0
        to: 1
        duration: 520
        onFinished: root.takeLines()
    }
    SequentialAnimation {
        id: enterAnim
        // The first layout of the new lines happens in here.
        PauseAnimation { duration: 60 }
        NumberAnimation {
            target: root
            property: "enter"
            from: 0
            to: root.enterLength
            duration: root.enterLength * 1000
        }
    }
    // 0..1 for a line at this height in the view: lines further down follow a little later.
    function arrival(y) {
        if (enter >= enterLength)
            return 1
        const wait = Math.max(0, Math.min(1, y / Math.max(1, height))) * 0.5
        const t = Math.max(0, Math.min(1, (enter - wait) / 0.95))
        return 1 - Math.pow(1 - t, 4)
    }

    // Style-adaptive typography and spacing metrics.
    // Set by hosts that size the text to their own window (the mini player).
    property real fontSizeOverride: 0
    readonly property real fontSize: {
        if (fontSizeOverride > 0)
            return fontSizeOverride
        const vh = appSettings.lyricsFontVh / 100.0
        if (uiStyle === "ios")
            return Math.max(18, Math.min(34, width * 0.1012) * (appSettings.lyricsFontVh / 5.0))
        if (uiStyle === "phone_landscape")
            // The same share of the column as in portrait: 34 pt on an iPhone.
            return Math.max(18, Math.min(windowHeight * 0.085, width * 0.094) * (appSettings.lyricsFontVh / 5.0))
        if (uiStyle === "ipados")
            return Math.max(18, Math.min(windowHeight * vh, width * 0.095))
        if (uiStyle === "tvos")
            // 76 pt beside a 523 pt cover, as on the Apple TV (the cover is PlayerColumn's tvArtSize).
            return Math.max(22, Math.min(windowWidth * 0.2725, windowHeight * 0.49) * 76 / 523
                                * appSettings.lyricsFontVh / 5.0)
        if (uiStyle === "macos_old") // Four sizes, by the width of the window.
            return (windowWidth < 1320 ? 28 : windowWidth < 1680 ? 38 : windowWidth < 2000 ? 50 : 72)
                * appSettings.lyricsFontVh / 5.0
        return Math.max(18,
            Math.min(windowHeight * vh,
                     windowWidth * (appSettings.lyricsFontVh * 1030.0 / 1376.0 / 100.0)))
    }
    readonly property real effectiveLineHeight: {
        if (uiStyle === "ios") return 1.21 // 34 pt on 41
        if (uiStyle === "phone_landscape") return 1.18
        if (uiStyle === "ipados") return 1.0833
        if (uiStyle === "tvos") return 1.2
        if (uiStyle === "macos_old") return 1.19
        return theme.lyricsLineHeight
    }
    readonly property real lineSpacing: {
        if (uiStyle === "ios") return Math.max(18, fontSize * 0.765) * appSettings.lyricsSpacing
        if (uiStyle === "phone_landscape") return Math.max(16, fontSize * 0.68) * appSettings.lyricsSpacing
        if (uiStyle === "ipados") return Math.max(24, fontSize * 0.85) * appSettings.lyricsSpacing
        if (uiStyle === "tvos") return fontSize * 1.316 * appSettings.lyricsSpacing
        if (uiStyle === "macos_old") return 36 * appSettings.lyricsSpacing
        return Math.max(25, fontSize * 0.735) * appSettings.lyricsSpacing
    }
    // Where the lines stop taking the pointer; controls cover them from here down.
    property real inputBottom: height
    // 0.0 = pin top edge of active line to anchorCenter (iOS portrait & iPadOS)
    // 0.5 = pin vertical center of active line to anchorCenter (phone landscape, macOS, tvOS)
    readonly property real anchorAlignment: (phoneAnchor > 0 && uiStyle === "phone_landscape") ? 0.0 : (uiStyle === "ios" || uiStyle === "ipados") ? 0.0 : 0.5
    // Hosts with a layout of their own say where the current line rests.
    property real anchorOverride: -1
    readonly property real anchorCenter: {
        if (anchorOverride >= 0)
            return anchorOverride
        if (uiStyle === "ios")
            return Math.max(0, windowHeight * 0.2736 - y)
        if (uiStyle === "phone_landscape") {
            if (phoneAnchor > 0)
                return phoneAnchor
            const topSolid = Math.max(12, Math.min(22, height * 0.13))
            const midBottom = Math.max(topSolid + 16, height - Math.max(20, height * 0.15))
            return (topSolid + midBottom) * 0.5
        }
        if (uiStyle === "ipados")
            return Math.max(0, windowHeight * 0.30 - y)
        // As on the Apple TV: the current line is centred on the cover.
        if (uiStyle === "tvos")
            return Math.max(0, windowHeight * 0.437 - y)
        // Level with the middle of the cover, which is the middle of the window.
        if (uiStyle === "macos_old")
            return Math.max(0, windowHeight * 0.5 - y)
        return Math.max(0, windowHeight * 0.3815 - y)
    }
    // The iOS 27 lyrics style keeps lines to 0.85 of the width on phone layouts too.
    // Every line in the middle of the view, whoever sings it.
    property bool centered: false
    // In portrait the margins are all there is to spare.
    readonly property real lineWidth: centered || uiStyle === "ios" ? root.width : uiStyle === "phone_landscape"
        ? root.width * (appSettings.iosLyrics ? root.theme.lyricsWidthCoefficient : 1.0)
        : uiStyle === "macos_old" ? windowWidth * 0.38 - 20
        : (uiStyle === "tvos" ? root.width * 0.94 : root.width * root.theme.lyricsWidthCoefficient)

    // Top & bottom edge fade stops in local LyricsColumn Y coordinates,
    // matching yourMusic's PortraitPlayerLayout.lyricsMaskStops / phoneLandscapeLyricsMaskStops.
    property real maskOpen: idleProgress >= 0 ? Math.min(1, idleProgress)
        : ((uiStyle === "ios" || uiStyle === "tvos") && controlsIdle) ? 1.0 : 0.0
    Behavior on maskOpen {
        enabled: root.idleProgress < 0
        NumberAnimation { duration: 300; easing.type: Easing.InOutQuad }
    }
    // Lets a host move the edge fades (the mini player, around its controls)
    // without resizing the view, which would lay every line out again.
    property var maskStopsOverride: null
    // Holding a line opens the share sheet; hosts without one turn this off.
    property bool shareOnHold: true
    readonly property vector4d maskStops: {
        if (maskStopsOverride)
            return maskStopsOverride
        const h = Math.max(1, height)
        if (uiStyle === "ios") {
            // A fade right under the header, shorter than before so the line there stays
            // fairly crisp like Apple Music, but long enough that no edge shows.
            // In a short view it ends where the current line starts.
            const topSolid = Math.max(12, Math.min(48, anchorCenter))
            const midBottom = Math.max(topSolid + 20, windowHeight * 0.52 - y)
            const controlsFade = Math.max(midBottom + 20, windowHeight * 0.65 - y)
            const fullFadeStart = Math.max(controlsFade + 20, windowHeight * 0.77 - y)
            return Qt.vector4d(topSolid, midBottom, controlsFade, fullFadeStart)
        }
        if (uiStyle === "tvos") {
            const topSolid = Math.max(1, h * 0.26)
            // Gone before the buttons above the progress bar.
            const midBottom = Math.max(topSolid + 20, h * 0.63)
            const controlsFade = Math.max(midBottom + 20, h * 0.735)
            const fullFadeStart = Math.max(controlsFade + 20, h * 0.86)
            return Qt.vector4d(topSolid, midBottom, controlsFade, fullFadeStart)
        }
        if (uiStyle === "phone_landscape" && phoneAnchor > 0) {
            // Apple fades 20 pt at the top and the last 96 pt before the footer.
            const footer = h - 38 * phoneUnit
            return Qt.vector4d(20 * phoneUnit, Math.max(22 * phoneUnit, footer - 96 * phoneUnit), footer, h - 24 * phoneUnit)
        }
        if (uiStyle === "phone_landscape") {
            const topSolid = Math.max(12, Math.min(22, h * 0.13))
            const midBottom = Math.max(topSolid + 16, h - Math.max(20, h * 0.15))
            const controlsFade = Math.max(midBottom + 8, h - 4)
            return Qt.vector4d(topSolid, midBottom, controlsFade, h)
        }
        if (uiStyle === "ipados") {
            const topSolid = Math.max(1, h * 0.15)
            const midBottom = Math.max(topSolid + 20, h * 0.80)
            const controlsFade = Math.max(midBottom + 20, h * 0.96)
            return Qt.vector4d(topSolid, midBottom, controlsFade, h)
        }
        if (uiStyle === "macos_old") {
            const fade = Math.min(128, h * 0.3)
            return Qt.vector4d(fade, h - fade, h, h)
        }
        const topSolid = Math.max(1, h * 0.12)
        const midBottom = Math.max(topSolid + 20, h * 0.88)
        return Qt.vector4d(topSolid, midBottom, h, h)
    }

    property bool layoutDirty: false
    property double annotationTrackUntilMs: 0

    function startAnnotationLayoutTrack() {
        annotationTrackUntilMs = Date.now() + 740
        annotationTrackAnim.running = true
        syncLayoutNow(true)
    }

    function lyricsPosition() {
        // Sing mode plays a moment behind the player.
        return root.nowPlaying.livePosition() + appSettings.lyricsOffsetMs / 1000.0
    }

    function escapeHtml(str) {
        return String(str || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
    }

    function syncLayoutNow(snapY) {
        const snap = Boolean(snapY)
        layoutDirty = false
        const count = lines ? lines.length : 0
        if (count === 0)
            return
        const offsets = []
        const heights = []
        let cursor = 0
        const creditGap = root.fontSize * 0.56 * 0.3
        for (let i = 0; i < count; ++i) {
            const item = linesRepeater.itemAt(i)
            if (!item) {
                retryTimer.restart()
                return
            }
            offsets.push(cursor)
            const h = Math.max(1, item.height)
            heights.push(h)
            const curCredit = Boolean(lines[i] && lines[i].isCredit)
            const nextCredit = Boolean(i + 1 < count && lines[i + 1] && lines[i + 1].isCredit)
            cursor += h + ((curCredit && nextCredit) ? creditGap : lineSpacing)
        }
        const interludeRowH = root.fontSize
        root.engine.setLayout(count, offsets, heights, root.height, root.anchorCenter, root.anchorAlignment, interludeRowH, root.lineSpacing, snap)
        if (!snap) {
            for (let i = 0; i < count; ++i) {
                const item = linesRepeater.itemAt(i)
                if (item) {
                    root.engine.bindItem(i, item, item.lineRenderer)
                    root.engine.bindPronunciation(i, item.pronRenderer)
                    if (item.hasBackground)
                        root.engine.bindBackground(i, item.bgContainer, item.bgRenderer, item.bgContentHeight, item.bgTopSpacing)
                }
            }
            root.engine.updatePlayback(root.lyricsPosition(), nowPlaying.playing, false)
        }
    }

    // How big what is sung now is, for hosts that fit something around it, and how much of
    // that is above the middle of the first line. Null when nothing is.
    function sungBox() {
        let first = null
        let end = 0
        let wide = 0
        for (let i = 0; i < linesRepeater.count; ++i) {
            const item = linesRepeater.itemAt(i)
            if (!item || !item.lineActive || item.isCredit)
                continue
            first = first || item
            end = Math.max(end, item.y + item.height + (item.bgIsBefore ? 0 : item.bgExtraHeight))
            wide = Math.max(wide, item.textWidth)
        }
        if (!first || wide <= 0)
            return null
        const above = first.height / 2 + (first.bgIsBefore ? first.bgExtraHeight : 0)
        return { width: wide, above: above, height: above + end - first.y - first.height / 2 }
    }

    // Picking a line with the remote (tvOS layout).
    readonly property bool browsing: root.engine.browseIndex >= 0

    function browse(direction) {
        scrollReturnTimer.stop()
        const picked = root.engine.browse(direction)
        if (picked)
            browseReleaseTimer.restart()
        return picked
    }

    function endBrowse() {
        browseReleaseTimer.stop()
        root.engine.endBrowse()
    }

    function playPickedLine() {
        const line = root.lines ? root.lines[root.engine.browseIndex] : null
        browseReleaseTimer.stop()
        if (!line || !root.nowPlaying.controlsAvailable) {
            root.engine.endBrowse()
            return
        }
        playFrom(line)
        if (!root.nowPlaying.playing)
            root.nowPlaying.play()
    }

    function playFrom(line) {
        const lyricTime = Number(line.time) || 0
        // Going back to a line already sung, for the recap. Previews have their own player.
        if (root.nowPlaying === playerBackend && lyricTime < playerBackend.livePosition() - 1)
            playHistory.lineReplayed(root.nowPlaying.title, root.nowPlaying.artist, line.text || "")
        root.engine.tapLine()
        root.nowPlaying.seek(Math.max(0, lyricTime - appSettings.lyricsOffsetMs / 1000.0))
        root.engine.updatePlayback(lyricTime, root.nowPlaying.playing, true)
    }

    function scheduleLayout() {
        if (layoutDirty)
            return
        layoutDirty = true
        Qt.callLater(syncLayoutNow)
    }

    function loadCurrentLines() {
        scrollReturnTimer.stop()
        fling.stop()
        root.engine.setLines(root.lines || [])
        retryTimer.restart()
    }

    onLinesChanged: loadCurrentLines()
    // The tvOS 27 lyrics style: chosen, or automatic on the tvOS layout.
    property bool tvLook: appSettings.lyricsStyle === "tvos"
        || (appSettings.lyricsStyle === "auto" && uiStyle === "tvos")
    onTvLookChanged: {
        root.engine.tvMotion = tvLook
        root.engine.updatePlayback(root.lyricsPosition(), nowPlaying.playing, true)
    }
    // The macOS 15 lyrics style: chosen, or automatic on the macOS (Old) layout.
    property bool oldMacLook: appSettings.lyricsStyle === "macos15"
        || (appSettings.lyricsStyle === "auto" && uiStyle === "macos_old")
    onOldMacLookChanged: {
        root.engine.oldMacMotion = oldMacLook
        root.engine.updatePlayback(root.lyricsPosition(), nowPlaying.playing, true)
    }
    // The engine retimes its lines when this flips, so place them again, paused or not.
    readonly property bool iosLook: appSettings.iosLyrics
    onIosLookChanged: root.engine.updatePlayback(root.lyricsPosition(), nowPlaying.playing, true)
    onUiStyleChanged: {
        endBrowse()
        scheduleLayout()
    }
    onYChanged: scheduleLayout()
    onHeightChanged: scheduleLayout()
    onWindowHeightChanged: scheduleLayout()
    onWindowWidthChanged: scheduleLayout()
    onFontSizeChanged: scheduleLayout()
    onLineSpacingChanged: scheduleLayout()
    onShowPronunciationChanged: startAnnotationLayoutTrack()
    onShowTranslationChanged: startAnnotationLayoutTrack()
    onSwapPronunciationChanged: startAnnotationLayoutTrack()
    readonly property bool compactPronunciation: appSettings.compactPronunciation
    readonly property bool pronounceLatinWords: appSettings.pronounceLatinWords
    onCompactPronunciationChanged: startAnnotationLayoutTrack()
    onPronounceLatinWordsChanged: startAnnotationLayoutTrack()

    Component.onCompleted: {
        root.engine.tvMotion = tvLook
        root.engine.oldMacMotion = oldMacLook
        if (lines.length === 0)
            takeLines()
        loadCurrentLines()
    }

    Connections {
        target: appSettings
        function onFontFamilyChanged() { root.scheduleLayout() }
        function onLyricsTextCaseChanged() { root.scheduleLayout() }
        function onLyricsOffsetMsChanged() {
            root.engine.updatePlayback(root.lyricsPosition(), root.nowPlaying.playing, false)
        }
    }

    Connections {
        target: root.nowPlaying
        function onPositionChanged() {
            // Pick up seeks while paused immediately
            if (!root.nowPlaying.playing && !root.leaving)
                root.engine.updatePlayback(root.lyricsPosition(), false, false)
        }
        function onPlayingChanged() {
            if (!root.leaving)
                root.engine.updatePlayback(root.lyricsPosition(), root.nowPlaying.playing, false)
        }
    }

    Timer {
        id: retryTimer
        interval: 16
        repeat: true
        onTriggered: {
            const count = root.lines ? root.lines.length : 0
            if (count === 0) {
                stop()
                return
            }
            if (linesRepeater.itemAt(count - 1)) {
                stop()
                root.syncLayoutNow()
            }
        }
    }

    Timer {
        id: scrollReturnTimer
        interval: 3000
        onTriggered: root.engine.endManualScroll()
    }

    // As on the Apple TV: 3 s after the last press the next line change goes back.
    Timer {
        id: browseReleaseTimer
        interval: 3000
        onTriggered: root.engine.releaseBrowse()
    }

    // Runs at full display refresh rate (60/120Hz) whenever playing or springs are moving.
    FrameAnimation {
        running: root.visible
            && (Qt.platform.os !== "android" || Qt.application.state === Qt.ApplicationActive)
            && !root.leaving
            && (root.nowPlaying.playing || root.engine.running)
        onTriggered: root.engine.step(root.lyricsPosition(), root.nowPlaying.playing)
    }

    // Locks line Y positions frame-by-frame during the 700ms pronunciation /
    // translation expand/collapse curve.
    FrameAnimation {
        id: annotationTrackAnim
        running: false
        onTriggered: {
            root.syncLayoutNow(true)
            if (Date.now() >= root.annotationTrackUntilMs)
                running = false
        }
    }

    onControlsIdleChanged: {
        if (controlsIdle && root.engine) // set before the engine when it starts out idle
            root.engine.setContainerHovered(false)
    }

    HoverHandler {
        id: containerHover
        // A finger is not a pointer resting over the lyrics.
        enabled: !root.controlsIdle && Qt.platform.os !== "android"
        readonly property bool overLines: hovered && point.position.y < root.inputBottom
        onOverLinesChanged: root.engine.setContainerHovered(!root.controlsIdle && overLines)
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: function (event) {
            const deltaY = event.pixelDelta.y !== 0
                ? event.pixelDelta.y
                : (event.angleDelta.y / 120) * 48
            if (!deltaY)
                return
            root.engine.wheelScroll(deltaY)
            scrollReturnTimer.restart()
            // Told once it clearly goes one way.
            const now = Date.now()
            if (now - lastMs > 200 || deltaY * travel < 0)
                travel = 0
            lastMs = now
            const before = Math.abs(travel)
            travel += deltaY
            if (before < 24 && Math.abs(travel) >= 24)
                root.scrolled(travel < 0)
        }
        property real travel: 0
        property real lastMs: 0
    }

    // Touch & pointer vertical drag scrolling for Android / touchscreens
    DragHandler {
        id: touchDrag
        target: null
        xAxis.enabled: false
        yAxis.enabled: true
        dragThreshold: 10
        property real lastY: 0
        property real lastMs: 0
        property real speed: 0 // pixels a second
        property bool byFinger: false

        onActiveChanged: {
            if (active) {
                fling.stop()
                lastY = activeTranslation.y
                lastMs = Date.now()
                speed = 0
                byFinger = centroid.device !== null && centroid.device.type === PointerDevice.TouchScreen
                scrollReturnTimer.stop()
            } else {
                // Let go while moving.
                if (Date.now() - lastMs < 80 && Math.abs(speed) > 50)
                    root.scrolled(speed < 0)
                // A flick carries on; a finger that came to rest first does not.
                if (byFinger && Date.now() - lastMs < 80 && Math.abs(speed) > 150) {
                    fling.speed = Math.max(-6000, Math.min(6000, speed))
                    fling.restart()
                } else {
                    root.engine.releaseScroll()
                }
                scrollReturnTimer.restart()
            }
        }

        onActiveTranslationChanged: {
            if (!active) return
            const dy = activeTranslation.y - lastY
            lastY = activeTranslation.y
            const now = Date.now()
            if (now > lastMs) {
                // After a rest, what the finger did before it no longer counts.
                const kept = now - lastMs < 80 ? 0.4 : 0
                speed = speed * kept + (dy * 1000 / (now - lastMs)) * (1 - kept)
                lastMs = now
            }
            if (Math.abs(dy) > 0.01) {
                if (byFinger)
                    root.engine.touchScroll(dy)
                else
                    root.engine.wheelScroll(dy)
                scrollReturnTimer.restart()
            }
        }
    }

    // Slows as an iPhone list does, losing 0.2% of its speed every millisecond.
    FrameAnimation {
        id: fling
        property real speed: 0
        onRunningChanged: if (!running && !touchDrag.active) root.engine.releaseScroll()
        onTriggered: {
            // Past an end it loses speed far faster, then springs back.
            const past = root.engine.touchScroll(speed * frameTime)
            speed *= Math.pow(past ? 0.98 : 0.998, frameTime * 1000)
            scrollReturnTimer.restart()
            if (Math.abs(speed) < 20 || root.leaving || !root.visible)
                stop()
        }
    }

    // A touch on moving lyrics only stops them; it does not also pick a line.
    property bool flingCaught: false
    function catchFling() {
        flingCaught = fling.running
        fling.stop()
    }
    // Under the lines, for a touch that lands between them.
    MouseArea {
        anchors.fill: parent
        enabled: fling.running
        onPressed: root.catchFling()
    }

    // Inset by -32px horizontally and -12px vertically so blur halos never
    // clip; lyrics_blend.frag applies the
    // 12% top/bottom fade mask and hardware plus-lighter blend in one GPU pass.
    Item {
        id: maskBox
        x: -32
        y: -12
        width: root.width + 64
        height: root.height + 24
        // Lines scrolled off the top keep no hold on the header's buttons.
        clip: true

        layer.enabled: true
        layer.smooth: true
        // For the wave's blur, only while one passes.
        layer.mipmap: root.leaving || root.enter < root.enterLength
        layer.effect: ShaderEffect {
            property vector4d maskStops: root.maskStops
            property real viewHeight: Math.max(1, root.height)
            property real padY: 12.0
            property real maskOpen: root.maskOpen
            property real leave: root.leave
            property real arrive: Math.min(1, root.enter / 1.3)
            property real seed: root.waveSeed
            property vector2d em: Qt.vector2d(root.fontSize / Math.max(1, maskBox.width),
                                              root.fontSize / Math.max(1, maskBox.height))
            property real emPixels: root.fontSize * Screen.devicePixelRatio * appSettings.uiScale
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/lyrics_blend.frag.qsb"
        }

        LyricsSpinner {
            anchors.centerIn: parent
            active: Boolean(root.nowPlaying.lyricsLoading) && (!root.lines || root.lines.length === 0)
            z: 2
        }

        Item {
            id: track
            x: 32
            y: 12
            // Right-hand singers end where the text does, not at the edge of the window.
            width: root.uiStyle === "macos_old" ? root.lineWidth : root.width
            height: root.height

            // Breathing instrumental interlude dots (gaps >= 7s)
            Item {
                id: interludeDots
                visible: root.engine.interludeActive && root.engine.interludeOpacity > 0.002
                x: root.centered ? Math.round((track.width - width) / 2) : root.engine.interludeRight ? (track.width - width) : 0
                y: root.engine.interludeY - height * 0.5
                width: dotsRow.implicitWidth
                height: dotsRow.implicitHeight
                // Half strength, so unlit and lit dots stay as dim as upcoming lines.
                opacity: root.engine.interludeOpacity * 0.5
                scale: root.engine.interludeScale
                transformOrigin: Item.Center

                Row {
                    id: dotsRow
                    // Dots sit half a font size apart, centre to centre.
                    readonly property real pitch: root.fontSize * 0.5
                    readonly property real dotSize: pitch * 0.62
                    spacing: pitch - dotSize
                    Rectangle {
                        width: dotsRow.dotSize
                        height: width
                        radius: width * 0.5
                        color: "#ffffff"
                        opacity: root.engine.interludeDot0
                    }
                    Rectangle {
                        width: dotsRow.dotSize
                        height: width
                        radius: width * 0.5
                        color: "#ffffff"
                        opacity: root.engine.interludeDot1
                    }
                    Rectangle {
                        width: dotsRow.dotSize
                        height: width
                        radius: width * 0.5
                        color: "#ffffff"
                        opacity: root.engine.interludeDot2
                    }
                }
            }

            Repeater {
                id: linesRepeater
                model: root.lines

                delegate: Item {
                    id: lineItem

                    required property var modelData
                    required property int index

                    objectName: "lyricLine_" + index
                    readonly property bool isCredit: Boolean(modelData.isCredit)
                    readonly property string creditUrl: modelData.creditUrl || ""
                    readonly property alias lineRenderer: wordLine
                    readonly property var pronRenderer: pronWordLoader.item
                    readonly property bool rightAligned: root.engine.isRightAligned(index)
                    readonly property bool rtlLine: root.engine.isRtlLine(index)
                    readonly property bool hasBackground: !isCredit && (Boolean(modelData.backgroundText)
                        || Boolean(modelData.backgroundWords && modelData.backgroundWords.length > 0))
                    readonly property real bgTopSpacing: Math.max(15, root.fontSize * 0.44)
                    readonly property var bgContainer: bgLoader.item
                    readonly property var bgRenderer: bgLoader.item ? bgLoader.item.renderer : null
                    readonly property real bgContentHeight: bgLoader.item ? bgLoader.item.contentHeight : 0

                    // TTML pronunciation & translation state + reveal animations
                    // (700ms cubic-bezier(0.22, 1, 0.36, 1) geometry, 550ms opacity)
                    readonly property string pronText: isCredit ? "" : (modelData.pronunciation || "")
                    readonly property var pronWords: isCredit ? [] : (modelData.pronunciationWords || [])
                    readonly property var origWords: isCredit ? [] : (modelData.words || [])
                    readonly property string transText: isCredit ? "" : (modelData.translation || "")
                    readonly property bool hasPronunciation: pronText.length > 0
                    readonly property bool hasTimedPronunciation: hasPronunciation && pronWords.length > 0
                    readonly property bool hasTranslation: transText.length > 0
                    readonly property bool pronVisible: root.showPronunciation && hasPronunciation
                    readonly property bool transVisible: root.showTranslation && hasTranslation
                    readonly property bool swapped: root.swapPronunciation && pronVisible
                    readonly property bool hasTimedSubLine: swapped ? (origWords.length > 0) : hasTimedPronunciation
                    readonly property bool pronIsRtl: /[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]/.test(pronText)
                    readonly property bool transIsRtl: /[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]/.test(transText)

                    property real pronProgress: pronVisible ? 1.0 : 0.0
                    Behavior on pronProgress {
                        NumberAnimation {
                            duration: 700
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                        }
                    }
                    property real pronAlpha: pronVisible ? 1.0 : 0.0
                    Behavior on pronAlpha {
                        NumberAnimation {
                            duration: 550
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                        }
                    }

                    property real transProgress: transVisible ? 1.0 : 0.0
                    Behavior on transProgress {
                        NumberAnimation {
                            duration: 700
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                        }
                    }
                    property real transAlpha: transVisible ? 1.0 : 0.0
                    Behavior on transAlpha {
                        NumberAnimation {
                            duration: 550
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                        }
                    }

                    readonly property bool useWordPronunciation: wordLine.wordPronunciationActive
                    readonly property real pronNaturalHeight: (hasTimedSubLine && pronWordLoader.item)
                        ? pronWordLoader.item.contentHeight
                        : pronPlainText.implicitHeight
                    readonly property real pronMarginTop: root.fontSize * 0.14 * pronProgress
                    readonly property real pronTotalHeight: (hasPronunciation && !useWordPronunciation)
                        ? (pronMarginTop + pronNaturalHeight * pronProgress)
                        : 0

                    readonly property real transNaturalHeight: transPlainText.implicitHeight
                    readonly property real transMarginTop: root.fontSize * ((useWordPronunciation && pronVisible) ? 0.08 : 0.28) * transProgress
                    readonly property real transTotalHeight: hasTranslation ? (transMarginTop + transNaturalHeight * transProgress) : 0

                    property real hoverOpacity: 0.0
                    // Height of the unfolded background vocal, set by the engine.
                    property real bgExtraHeight: 0.0
                    readonly property bool bgIsBefore: Boolean(modelData.backgroundBefore)
                    property real lineOpacity: 0.55
                    property bool lineActive: false
                    readonly property real textWidth: Math.max(wordLine.contentWidth,
                        !pronVisible || useWordPronunciation ? 0 : hasTimedSubLine && pronWordLoader.item
                            ? pronWordLoader.item.contentWidth : pronPlainText.contentWidth,
                        transVisible ? transPlainText.contentWidth : 0,
                        bgExtraHeight > 1 && bgRenderer ? bgRenderer.contentWidth : 0)
                    property real blurPx: 0.0
                    readonly property bool useBlur: root.useLineBlur

                    x: rightAligned ? (track.width - width) : 0
                    width: root.lineWidth
                    height: Math.max(1, isCredit ? creditText.implicitHeight : (wordLine.contentHeight + pronTotalHeight + transTotalHeight))
                    transformOrigin: root.centered ? Item.Center : rightAligned ? Item.Right : Item.Left

                    readonly property real arrived: root.enter >= root.enterLength ? 1 : root.arrival(y)
                    transform: Translate { y: (1 - lineItem.arrived) * root.fontSize * 1.8 }

                    // Hover plate (outside text blur & opacity, matching .lyrics-line-hover)
                    SmoothRect {
                        visible: !lineItem.isCredit
                        x: -root.fontSize * 0.266667
                        y: -root.fontSize * 0.233333 - (lineItem.bgIsBefore ? lineItem.bgExtraHeight : 0)
                        width: lineItem.width + root.fontSize * 0.533334
                        height: lineItem.height + lineItem.bgExtraHeight + root.fontSize * 0.466666
                        radius: root.fontSize * 0.266667
                        color: "#14ffffff"
                        opacity: lineItem.hoverOpacity
                    }

                    // Credit line renderer (.lyrics-line.is-credit: 0.56em, bold label + regular names)
                    Item {
                        id: creditSource
                        x: -20
                        y: -20
                        width: lineItem.width + 40
                        height: Math.max(1, creditText.implicitHeight) + 40
                        visible: lineItem.isCredit

                        Text {
                            id: creditText
                            x: 20
                            y: 20
                            width: lineItem.width
                            textFormat: Text.StyledText
                            text: lineItem.isCredit
                                ? ("<b>" + root.escapeHtml(lineItem.modelData.creditLabel || "") + "</b> "
                                   + root.escapeHtml(lineItem.modelData.text || ""))
                                : ""
                            color: "#ffffff"
                            opacity: lineItem.lineOpacity
                            font.family: root.theme.fontFamily
                            font.pixelSize: Math.max(11, root.fontSize * 0.56)
                            font.weight: Font.Normal
                            lineHeight: 1.3
                            wrapMode: Text.Wrap
                            horizontalAlignment: root.centered ? Text.AlignHCenter : Text.AlignLeft
                        }
                    }

                    // Composite line container (main lyric + animated TTML pronunciation &
                    // translation) so the 2-pass Gaussian blur covers all sub-lines together.
                    Item {
                        id: lineContent
                        x: -20
                        y: -20
                        width: lineItem.width + 40
                        height: lineItem.height + 40
                        visible: !lineItem.isCredit

                        // GPU word-by-word lyric renderer (Retina glyph atlas + single-draw-call
                        // karaoke sweep + word lift + per-glyph emphasis stagger/scale/glow).
                        // Fixed 20px transparent padding prevents FBO reallocation and halo clipping.
                        LyricLineItem {
                            censor: appSettings.explicitFilter
                            wholeLine: appSettings.lineByLine
                            iosMotion: !root.tvLook
                            tvMotion: root.tvLook
                            pointScale: root.windowHeight / 1080
                            id: wordLine
                            x: 0
                            centered: root.centered
                            y: 0
                            width: lineItem.width + 40
                            height: Math.max(1, contentHeight) + 40
                            padding: 20
                            text: lineItem.isCredit ? "" : ((!lineItem.useWordPronunciation && lineItem.swapped) ? lineItem.pronText : (lineItem.modelData.text || ""))
                            words: lineItem.isCredit ? [] : ((!lineItem.useWordPronunciation && lineItem.swapped) ? lineItem.pronWords : (lineItem.modelData.words || []))
                            pronunciationWords: lineItem.isCredit ? [] : lineItem.pronWords
                            pronunciationProgress: lineItem.pronProgress
                            pronunciationAlpha: lineItem.pronAlpha
                            swapPronunciation: lineItem.swapped
                            compactPronunciation: appSettings.compactPronunciation
                            pronounceLatinWords: appSettings.pronounceLatinWords
                            animatePronunciation: appSettings.animatePronunciation
                            fontFamily: root.theme.fontFamily
                            arabicFontFamily: root.theme.arabicFontFamily
                            fontSize: root.fontSize
                            fontWeight: root.fontWeight
                            systemSpacing: root.phoneText
                            textCase: appSettings.lyricsTextCase
                            lineHeightFactor: root.effectiveLineHeight
                            lineWidth: lineItem.width
                            rightAligned: lineItem.rightAligned
                            rtl: (!lineItem.useWordPronunciation && lineItem.swapped) ? lineItem.pronIsRtl : lineItem.rtlLine
                            dpr: Screen.devicePixelRatio * appSettings.uiScale
                        }

                        // Line-level TTML pronunciation fallback (used for Arabic/RTL lines
                        // and line-synced lyrics without word timings)
                        Item {
                            id: pronBox
                            visible: !lineItem.useWordPronunciation && lineItem.hasPronunciation && (lineItem.pronProgress > 0.001 || lineItem.pronAlpha > 0.001)
                            x: 20
                            y: 20 + wordLine.contentHeight + lineItem.pronMarginTop
                            width: lineItem.width
                            height: Math.max(0, lineItem.pronNaturalHeight * lineItem.pronProgress)

                            // Timed sub-line (pronunciation normally, or original lyric when swapped)
                            Loader {
                                id: pronWordLoader
                                active: !lineItem.useWordPronunciation && lineItem.hasTimedSubLine && (lineItem.pronProgress > 0.001 || lineItem.pronAlpha > 0.001)
                                x: -16
                                y: -16 - root.fontSize * 0.45 * (1.0 - lineItem.pronProgress)
                                sourceComponent: LyricLineItem {
                                    censor: appSettings.explicitFilter
                                    wholeLine: appSettings.lineByLine
                                    iosMotion: !root.tvLook
                                    tvMotion: root.tvLook
                                    pointScale: root.windowHeight / 1080
                                    readonly property bool subIsRtl: lineItem.swapped ? lineItem.rtlLine : lineItem.pronIsRtl
                                    width: lineItem.width + 32
                                    height: Math.max(1, contentHeight) + 32
                                    padding: 16
                                    centered: root.centered
                                    text: lineItem.swapped ? (lineItem.modelData.text || "") : lineItem.pronText
                                    words: lineItem.swapped ? lineItem.origWords : lineItem.pronWords
                                    fontFamily: subIsRtl ? root.theme.arabicFontFamily : root.theme.fontFamily
                                    arabicFontFamily: root.theme.arabicFontFamily
                                    fontSize: root.fontSize * (lineItem.swapped ? (subIsRtl ? 0.56 : 0.52) : (subIsRtl ? 0.56 : 0.48))
                                    fontWeight: root.fontWeight
                                    systemSpacing: root.phoneText
                                    textCase: appSettings.lyricsTextCase
                                    lineHeightFactor: subIsRtl ? 1.35 : 1.22
                                    lineWidth: lineItem.width
                                    rightAligned: lineItem.rightAligned
                                    rtl: subIsRtl
                                    animateMotion: appSettings.animatePronunciation
                                    dpr: Screen.devicePixelRatio * appSettings.uiScale
                                    opacity: lineItem.pronAlpha * (lineItem.swapped ? 0.72 : 1.0)
                                    Component.onCompleted: root.engine.bindPronunciation(lineItem.index, this)
                                    Component.onDestruction: root.engine.bindPronunciation(lineItem.index, null)
                                }
                            }

                            // Plain fallback when the sub-line has no word timings
                            Text {
                                id: pronPlainText
                                visible: !lineItem.hasTimedSubLine
                                x: 0
                                y: -root.fontSize * 0.45 * (1.0 - lineItem.pronProgress)
                                width: lineItem.width
                                text: lineItem.swapped ? (lineItem.modelData.text || "") : lineItem.pronText
                                color: "#ffffff"
                                opacity: lineItem.lineOpacity * 0.72 * lineItem.pronAlpha
                                font.family: (!lineItem.swapped && lineItem.pronIsRtl)
                                    ? root.theme.arabicFontFamily
                                    : (lineItem.swapped && lineItem.rtlLine ? root.theme.arabicFontFamily : root.theme.fontFamily)
                                font.pixelSize: Math.max(10, root.fontSize * (lineItem.swapped ? 0.52 : (lineItem.pronIsRtl ? 0.56 : 0.48)))
                                font.weight: root.fontWeight
                                font.letterSpacing: root.fontSize * 0.48 * 0.005
                                lineHeight: (!lineItem.swapped && lineItem.pronIsRtl) ? 1.35 : 1.22
                                wrapMode: Text.Wrap
                                horizontalAlignment: root.centered ? Text.AlignHCenter : lineItem.rightAligned ? Text.AlignRight : Text.AlignLeft
                            }
                        }

                        // TTML translation sub-line
                        Item {
                            id: transBox
                            visible: lineItem.hasTranslation && (lineItem.transProgress > 0.001 || lineItem.transAlpha > 0.001)
                            x: 20
                            y: 20 + wordLine.contentHeight + lineItem.pronTotalHeight + lineItem.transMarginTop
                            width: lineItem.width
                            height: Math.max(0, lineItem.transNaturalHeight * lineItem.transProgress)

                            Text {
                                id: transPlainText
                                x: 0
                                y: -root.fontSize * 0.45 * (1.0 - lineItem.transProgress)
                                width: lineItem.width
                                text: lineItem.transText
                                color: "#ffffff"
                                opacity: lineItem.lineOpacity * (lineItem.lineActive ? 0.62 : 1.0) * lineItem.transAlpha
                                font.family: lineItem.transIsRtl ? root.theme.arabicFontFamily : root.theme.fontFamily
                                font.pixelSize: Math.max(10, root.fontSize * 0.48)
                                font.weight: root.fontWeight
                                font.letterSpacing: root.fontSize * 0.48 * 0.005
                                lineHeight: 1.22
                                wrapMode: Text.Wrap
                                horizontalAlignment: root.centered ? Text.AlignHCenter : lineItem.rightAligned ? Text.AlignRight : Text.AlignLeft
                            }
                        }
                    }

                    // True 2-pass separable Gaussian blur matching CSS filter: blur(blurPx).
                    // Loaded only while blurPx > 0.1 so unblurred rows bypass both FBOs cleanly.
                    Loader {
                        id: blurLoader
                        active: lineItem.useBlur
                        x: -20
                        y: -20
                        width: lineItem.width + 40
                        height: lineItem.height + 40
                        sourceComponent: Item {
                            anchors.fill: parent
                            // Hand the line back first, or it stays hidden after blur is switched off.
                            Component.onDestruction: { lineTex.hideSource = false; lineTex.sourceItem = null }

                            ShaderEffectSource {
                                id: lineTex
                                sourceItem: lineItem.isCredit ? creditSource : lineContent
                                hideSource: true
                                live: true
                                smooth: true
                            }

                            ShaderEffect {
                                id: blurH
                                anchors.fill: parent
                                visible: false
                                layer.enabled: true
                                layer.smooth: true
                                property var sourceTexture: lineTex
                                property real sigma: lineItem.blurPx * Screen.devicePixelRatio * appSettings.uiScale
                                property int radius: sigma > 0.05 ? Math.min(48, Math.ceil(2.5 * sigma)) : 0
                                property vector2d direction: Qt.vector2d(1, 0)
                                property vector2d texel: Qt.vector2d(
                                    1.0 / Math.max(1.0, width * Screen.devicePixelRatio * appSettings.uiScale),
                                    1.0 / Math.max(1.0, height * Screen.devicePixelRatio * appSettings.uiScale))
                                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                fragmentShader: "qrc:/shaders/line_blur.frag.qsb"
                            }

                            ShaderEffect {
                                id: blurV
                                anchors.fill: parent
                                property var sourceTexture: blurH
                                property real sigma: lineItem.blurPx * Screen.devicePixelRatio * appSettings.uiScale
                                property int radius: sigma > 0.05 ? Math.min(48, Math.ceil(2.5 * sigma)) : 0
                                property vector2d direction: Qt.vector2d(0, 1)
                                property vector2d texel: Qt.vector2d(
                                    1.0 / Math.max(1.0, width * Screen.devicePixelRatio * appSettings.uiScale),
                                    1.0 / Math.max(1.0, height * Screen.devicePixelRatio * appSettings.uiScale))
                                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                fragmentShader: "qrc:/shaders/line_blur.frag.qsb"
                            }
                        }
                    }

                    // Folded background vocal phrase (0.5417em, independent slide/scale/opacity
                    // springs emerging from behind the lead line with word-timed karaoke sweep).
                    Loader {
                        id: bgLoader
                        z: -1
                        active: lineItem.hasBackground
                        sourceComponent: Item {
                            id: bgBox
                            readonly property alias renderer: bgWordLine
                            readonly property real contentHeight: bgWordLine.contentHeight
                            width: lineItem.width
                            height: Math.max(1, bgWordLine.contentHeight)
                            visible: false
                            transformOrigin: root.centered ? Item.Top : lineItem.rightAligned ? Item.TopRight : Item.TopLeft

                            LyricLineItem {
                                censor: appSettings.explicitFilter
                                wholeLine: appSettings.lineByLine
                                iosMotion: !root.tvLook
                                tvMotion: root.tvLook
                                pointScale: root.windowHeight / 1080
                                id: bgWordLine
                                x: -16
                                centered: root.centered
                                y: -16
                                width: bgBox.width + 32
                                height: Math.max(1, contentHeight) + 32
                                padding: 16
                                text: lineItem.modelData.backgroundText || ""
                                words: lineItem.modelData.backgroundWords || []
                                fontFamily: root.theme.fontFamily
                                arabicFontFamily: root.theme.arabicFontFamily
                                fontSize: root.fontSize * 0.5417
                                fontWeight: root.fontWeight
                                systemSpacing: root.phoneText
                                textCase: appSettings.lyricsTextCase
                                lineHeightFactor: root.effectiveLineHeight
                                lineWidth: bgBox.width
                                rightAligned: lineItem.rightAligned
                                rtl: lineItem.rtlLine
                                backgroundLine: true
                                dpr: Screen.devicePixelRatio * appSettings.uiScale
                                onContentHeightChanged: {
                                    root.engine.bindBackground(
                                        lineItem.index, bgBox, bgWordLine,
                                        bgWordLine.contentHeight, lineItem.bgTopSpacing)
                                }
                            }

                            Component.onCompleted: {
                                root.engine.bindBackground(
                                    lineItem.index, bgBox, bgWordLine,
                                    bgWordLine.contentHeight, lineItem.bgTopSpacing)
                            }
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -6
                        // On a phone one tap picks a line, controls showing or not.
                        enabled: !root.controlsIdle || root.phoneStyle || Qt.platform.os === "android"
                        hoverEnabled: !root.controlsIdle && Qt.platform.os !== "android"
                        pressAndHoldInterval: Qt.platform.os === "android" ? 500 : 420
                        property bool heldForShare: false
                        property real holdStartX: 0
                        property real holdStartY: 0
                        property bool holdMoved: false
                        cursorShape: (lineItem.isCredit && lineItem.creditUrl.length > 0)
                            ? Qt.PointingHandCursor
                            : Qt.ArrowCursor
                        onEntered: if (!lineItem.isCredit && appSettings.tapToSeek) root.engine.setLineHovered(lineItem.index, true)
                        onExited: if (!lineItem.isCredit) root.engine.setLineHovered(lineItem.index, false)
                        onPressed: function (ev) {
                            root.catchFling()
                            heldForShare = false
                            holdMoved = false
                            holdStartX = ev.x
                            holdStartY = ev.y
                            if (!lineItem.isCredit)
                                root.engine.setLinePressed(lineItem.index, true)
                        }
                        onPositionChanged: function (ev) {
                            if (pressed && !holdMoved && Math.hypot(ev.x - holdStartX, ev.y - holdStartY) > 10)
                                holdMoved = true
                        }
                        onPressAndHold: {
                            if (!root.shareOnHold || lineItem.isCredit || holdMoved) return
                            heldForShare = true
                            // Capture exact transformed screen rect of the held lyric line.
                            const textH = Math.max(1, wordLine.contentHeight)
                            const tightW = wordLine.contentWidth > 4
                                ? Math.min(lineItem.width, wordLine.contentWidth)
                                : lineItem.width
                            const localLeft = lineItem.rightAligned ? (lineItem.width - tightW) : 0
                            const localRight = localLeft + tightW
                            const p0 = lineItem.mapToItem(null, localLeft, 0)
                            const p1 = lineItem.mapToItem(null, localRight, textH)
                            const rectW = Math.max(1, p1.x - p0.x)
                            const paintedFontPx = tightW > 0
                                ? root.fontSize * (rectW / tightW)
                                : root.fontSize
                            const geom = {
                                left: p0.x - 14,
                                top: p0.y - 4,
                                right: p1.x + 14,
                                bottom: p1.y + 4,
                                textLeft: p0.x,
                                textTop: p0.y,
                                textRight: p1.x,
                                fontPx: paintedFontPx
                            }
                            root.engine.setLinePressed(lineItem.index, false)
                            root.shareLyricRequested(lineItem.index, geom)
                        }
                        onReleased: {
                            if (heldForShare) {
                                heldForShare = false
                                return
                            }
                            if (lineItem.isCredit) {
                                if (containsMouse && lineItem.creditUrl.length > 0)
                                    Qt.openUrlExternally(lineItem.creditUrl)
                                return
                            }
                            root.engine.setLinePressed(lineItem.index, false)
                            const stoppedScroll = root.flingCaught
                            root.flingCaught = false
                            if (containsMouse && appSettings.tapToSeek && !stoppedScroll) {
                                scrollReturnTimer.stop()
                                root.playFrom(lineItem.modelData)
                            }
                        }
                        onCanceled: {
                            heldForShare = false
                            if (!lineItem.isCredit) root.engine.setLinePressed(lineItem.index, false)
                        }
                    }

                    Component.onCompleted: {
                        root.engine.bindItem(index, lineItem, wordLine)
                        root.engine.bindPronunciation(index, pronWordLoader.item)
                        root.scheduleLayout()
                    }
                    onHeightChanged: {
                        if (!annotationTrackAnim.running)
                            root.scheduleLayout()
                    }
                }
            }
        }
    }

    // Over the lines where controls sit on top of them: neither the pointer nor a
    // click gets through the gaps between those controls.
    MouseArea {
        x: -32
        y: root.inputBottom
        width: root.width + 64
        height: Math.max(0, root.height - y + 12)
        visible: height > 0 && root.inputBottom < root.height
        hoverEnabled: true
    }

    // With the controls away, a tap where they were or beside the lyrics brings them back. A tap
    // on a line still plays from it, and leaves them away.
    component WakeArea: MouseArea {
        enabled: root.phoneStyle && root.controlsIdle
        visible: enabled
        onPressed: root.catchFling()
        onCanceled: root.flingCaught = false
        onClicked: {
            const stoppedScroll = root.flingCaught
            root.flingCaught = false
            if (!stoppedScroll)
                root.controlsRequested()
        }
    }
    WakeArea {
        y: root.controlsTop
        width: root.width
        height: Math.max(0, root.height - y)
    }
    WakeArea {
        x: -width
        width: root.sideRoom
        height: root.height
    }
    WakeArea {
        x: root.width
        width: root.sideRoom
        height: root.height
    }

    // The picked line's time, just over the line. There are two, so one can fade out on
    // the line it was on while the other appears on the next.
    property int timeSlot: 0
    property var timeLines: [-1, -1]
    Connections {
        target: root.engine
        function onBrowseIndexChanged() {
            const index = root.engine.browseIndex
            if (index < 0)
                return
            const slot = 1 - root.timeSlot
            const next = root.timeLines.slice()
            next[slot] = index
            root.timeLines = next
            root.timeSlot = slot
        }
    }
    Repeater {
        model: 2
        delegate: TvLyricTime {
            required property int index
            readonly property int line: root.timeLines[index]
            readonly property Item row: line >= 0 && line < linesRepeater.count ? linesRepeater.itemAt(line) : null
            theme: root.theme
            point: root.windowHeight / 1080
            seconds: row ? Number(row.modelData.time) || 0 : 0
            shown: root.browsing && root.timeSlot === index && row !== null
            x: row ? row.x + (row.rightAligned ? row.width - width : 0) : 0
            y: row ? row.y - height - (row.bgIsBefore ? row.bgExtraHeight : 0) : 0
        }
    }
}
