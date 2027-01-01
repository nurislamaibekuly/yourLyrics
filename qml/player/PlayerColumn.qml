pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import YourLyrics 1.0
import "../solarium"
import "../ui"
import "PlaybackMotion.js" as Motion
import "../solarium/SolariumSprings.js" as Springs

Item {
    id: root

    required property var nowPlaying
    // The person's own title and artist for this song, or the player's.
    readonly property string shownTitle: (songFiles.namesRevision, songFiles.shownTitle(nowPlaying.title, nowPlaying.artist))
    readonly property string shownArtist: (songFiles.namesRevision, songFiles.shownArtist(nowPlaying.title, nowPlaying.artist))
    required property var theme
    required property var appWindow
    required property var menuView
    property Item backdropSource: null
    // Where the full-window picture is drawn: under everything, so the glass above can see it.
    property Item immersiveHost: null
    property string uiStyle: "macos"
    property bool lyricsVisible: true
    property bool iosControlsIdle: false
    property bool tvosControlsIdle: false
    // Immersive artwork without lyrics, and nobody touching anything: only the cover is left.
    property bool immersiveIdle: false
    // macOS 15 layout: the pointer has been still, so the buttons are away.
    property bool oldMacIdle: false
    property bool menuFocused: false
    property bool progressFocused: false
    readonly property bool menuOpen: menuView ? menuView.isOpen : false
    property alias remoteMenuButton: metadataMenu
    property alias remoteProgressBar: progressBar
    function openPlayerMenu() { metadataMenu.openMenu() }
    function closeMenu() { if (menuView) menuView.close() }

    signal openSettings()
    signal openLyrics()
    signal toggleLyrics()
    signal openSources()
    signal openAmbient()
    signal openFavorites()

    readonly property bool isIos: uiStyle === "ios"
    readonly property bool isPhoneLandscape: uiStyle === "phone_landscape"
    readonly property bool isIpados: uiStyle === "ipados"
    readonly property bool isTvos: uiStyle === "tvos"
    readonly property bool isOldMac: uiStyle === "macos_old"
    readonly property bool isMacos: !isIos && !isPhoneLandscape && !isIpados && !isTvos && !isOldMac
    readonly property bool iosCompact: isIos && lyricsVisible
    // Portrait iOS, opening and closing the lyrics as Apple Music does it. The cover and the
    // lyrics (in Main.qml) move on one spring. The title block moves straight up or down on
    // its own, a little slower on the way back to the big cover. There are two of them, one
    // for each place: they travel together while one fades into the other.
    // Plain values: a binding would jump to the end before the animation starts.
    property real iosCompactProgress: 0
    property real iosMetaProgress: 0
    property real _bigMetaAlpha: 1
    property real _smallMetaAlpha: 0
    property var _compactSpring: null
    property var _metaSpring: null
    function _placeCompact() {
        const target = iosCompact ? 1.0 : 0.0
        metaSwap.stop()
        _compactSpring = null
        _metaSpring = null
        iosCompactProgress = target
        iosMetaProgress = target
        _bigMetaAlpha = 1.0 - target
        _smallMetaAlpha = target
    }
    onIosCompactChanged: {
        // Turning the phone swaps the whole layout at once.
        if (!isIos || !_settled || _bleedStyle !== uiStyle) {
            _placeCompact()
            return
        }
        const target = iosCompact ? 1.0 : 0.0
        metaSwap.stop()
        _compactSpring = Springs.springTo(_compactSpring, iosCompactProgress, target, 450, 45)
        _metaSpring = Springs.springTo(_metaSpring, iosMetaProgress, target,
            iosCompact ? 450 : 350, iosCompact ? 45 : 40)
        compactAnim.running = true

        metaOut.property = iosCompact ? "_bigMetaAlpha" : "_smallMetaAlpha"
        metaIn.property = iosCompact ? "_smallMetaAlpha" : "_bigMetaAlpha"
        // Turned around halfway: only what is left of each fade.
        // Opening, the new one waits until the old one is gone, as in Apple Music. Closing, it
        // comes in as soon as it is clear of the cover: waiting there too looks like a delay.
        metaOut.duration = 100 * root[metaOut.property]
        metaWait.duration = iosCompact ? metaOut.duration : 60 * root[metaOut.property]
        metaIn.duration = (iosCompact ? 180 : 140) * (1.0 - root[metaIn.property])
        metaSwap.start()
    }
    ParallelAnimation {
        id: metaSwap
        NumberAnimation {
            id: metaOut
            target: root
            to: 0
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1]
        }
        SequentialAnimation {
            PauseAnimation { id: metaWait }
            NumberAnimation {
                id: metaIn
                target: root
                to: 1
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1]
            }
        }
    }
    FrameAnimation {
        id: compactAnim
        function step(spring) {
            if (!spring)
                return null
            Springs.stepAnalyticalSpring(spring, Math.min(frameTime, 0.05))
            return Springs.isAnalyticalSettled(spring, 0.0005, 0.002) ? null : spring
        }
        onTriggered: {
            const target = root.iosCompact ? 1.0 : 0.0
            root._compactSpring = step(root._compactSpring)
            root._metaSpring = step(root._metaSpring)
            root.iosCompactProgress = root._compactSpring ? root._compactSpring.value : target
            root.iosMetaProgress = root._metaSpring ? root._metaSpring.value : target
            if (!root._compactSpring && !root._metaSpring)
                running = false
        }
    }

    readonly property real vh: height / 100

    // iOS metrics (full-width on widescreen with 460px phone cluster)
    readonly property real iosCluster: Math.min(width, 460)
    readonly property real iosInset: width * 0.082
    readonly property real iosContentW: width * 0.836
    readonly property real iosClusterLeft: Math.min((width - iosCluster) / 2, iosInset)
    readonly property real iosCompactArtSize: iosCluster * 0.183
    readonly property real iosExpandedArtSize: Math.min(width * 0.88, height * 0.46)
    readonly property real iosCompactArtLeft: Math.min(iosClusterLeft + iosCluster * 0.085, width * 0.0813)
    readonly property real iosExpandedArtLeft: (width - iosExpandedArtSize) / 2
    readonly property real iosCompactArtTop: height * 0.15 - iosCompactArtSize / 2
    readonly property real iosCompactTitleSize: 17
    readonly property real iosCompactArtistSize: 16
    readonly property real iosCompactFade: 12 // just short of the cover
    readonly property real iosExpandedArtTop: height * 0.311 - iosExpandedArtSize / 2
    readonly property real iosExpandedTitleSize: theme.clamp(18, width * 0.0498, 21)
    readonly property real iosExpandedArtistSize: iosExpandedTitleSize
    readonly property real iosExpandedBlockH: iosExpandedTitleSize * 1.24 + iosExpandedArtistSize * 1.24
    readonly property real iosCompactTitleX: iosCompactArtLeft + iosCompactArtSize + iosCluster * 0.0304
    readonly property real iosCompactTitleY: iosCompactArtTop + iosCompactArtSize / 2 - 20
    readonly property real iosCompactArtistY: iosCompactTitleY + 20
    readonly property real iosExpandedTitleY: Math.min(height * 0.563, height * 0.655 - iosExpandedBlockH - Math.max(14, height * 0.024))
    readonly property real iosExpandedArtistY: iosExpandedTitleY + iosExpandedTitleSize * 1.24

    // iPhone landscape, from Apple Music on iOS 27: the cover fills the height between 38 pt
    // margins, or half the width if that is less, and the column beside it keeps the same
    // height, its last 38 pt being the lyrics, AirPlay and queue buttons. Sizes are Apple's
    // points on an 874 x 402 screen, scaled to the window.
    readonly property real phoneUnit: Math.max(0.8, Math.min(height / 402, width / 874))
    readonly property real phoneGap: 35 * phoneUnit
    readonly property real phoneArtSize: Math.max(100, Math.min(height - 76 * phoneUnit, (width - 200 * phoneUnit) / 2))
    // In very wide windows the column stays in proportion and the pair is centred.
    readonly property real phoneRightW: Math.max(180, Math.min(width - 148 * phoneUnit - phoneArtSize - phoneGap,
                                                               phoneArtSize * 1.25))
    readonly property real phoneArtLeft: Math.max(16, (width - phoneArtSize - phoneGap - phoneRightW) / 2 + 4 * phoneUnit)
    readonly property real phoneArtTop: (height - phoneArtSize) / 2
    readonly property real phoneRightX: phoneArtLeft + phoneArtSize + phoneGap
    readonly property real phoneTitleSize: Math.max(17, 20 * phoneUnit)
    readonly property real phoneArtistSize: phoneTitleSize
    readonly property real phoneLinePitch: Math.max(phoneTitleSize * 1.14, phoneArtSize * 0.069)
    // The header sits by the progress bar, and moves to the top of the column over the lyrics.
    readonly property real phoneHeaderMid: phoneArtTop + phoneArtSize * (0.074 + 0.1125 * slideProgress)
    readonly property real phoneFooterTop: phoneArtTop + phoneArtSize - 38 * phoneUnit
    readonly property real phoneActionsY: phoneFooterTop + 19 * phoneUnit
    // The sing button over the lyrics.
    readonly property real phoneFloatY: phoneArtTop + phoneArtSize * 0.71
    readonly property real phoneLyricsTop: phoneArtTop + phoneArtSize * 0.074 + phoneLinePitch / 2 + phoneTitleSize * 0.62 + 4 * phoneUnit
    // Down to the cover's bottom edge: the lyrics get the footer's room when it leaves.
    readonly property real phoneLyricsHeight: Math.max(120, phoneArtTop + phoneArtSize - phoneLyricsTop)
    readonly property real phoneLyricsAnchor: phoneArtTop + phoneArtSize * 0.34 - phoneLyricsTop
    // How far a paused cover shrinks. Beside a full-height column it only steps back a
    // little, so the two still line up.
    readonly property real pausedScale: isPhoneLandscape ? 0.93 : 0.73
    readonly property bool controlsHidden: (isPhoneLandscape && lyricsVisible) || (isIos && iosControlsIdle) || (isTvos && tvosControlsIdle)
        || immersiveIdle || oldMacIdle
    property real phoneControlsAlpha: isIos ? Math.max(0, Math.min(1, iosShown)) : (controlsHidden ? 0.0 : 1.0)

    // Apple Music on iOS. Leaving, idle controls fade on a spring (mass 1, stiffness 986, damping
    // 62) and sink on the slower (300, 40). Coming back, both run on (300, 40). The time bar sinks
    // all the way to the bottom edge; the rows under it go less far, so they close up on the way.
    // What floats over the lyrics only fades, and comes back 0.15 s later. In landscape only the
    // footer leaves: it slides out below on (300, 40).
    property bool phoneIdle: false
    readonly property bool springHidden: isPhoneLandscape ? phoneIdle : controlsHidden
    readonly property real iosShown: fadeSpring.value
    readonly property real iosSettled: moveSpring.value
    readonly property real iosFloating: floatSpring.value
    readonly property real iosDrop: isIos
        ? Math.max(0, height - 34 - (timeY + timeSize * 1.2)) * (1 - iosSettled) : 0
    readonly property real iosButtonsDrop: iosDrop * 0.9
    readonly property real iosVolumeDrop: iosDrop * 0.8
    readonly property real iosFooterDrop: iosDrop * 0.4
    readonly property real phoneFooterDrop: isPhoneLandscape ? (height - phoneFooterTop) * (1 - iosSettled) : 0
    // Turned around halfway it keeps its speed, as Apple's does.
    component ControlsSpring: FrameAnimation {
        property real value: 1
        property real speed: 0
        property real target: 1
        property real stiffness: 300
        property real damping: 40
        function go(to, k, c) {
            target = to
            stiffness = k
            damping = c
            running = true
        }
        onTriggered: {
            const t = Math.min(frameTime, 0.05)
            const a = damping / 2
            const x = value - target
            const d = stiffness - a * a
            const r = Math.sqrt(Math.abs(d))
            const co = d > 0 ? Math.cos(r * t) : Math.cosh(r * t)
            const si = (d > 0 ? Math.sin(r * t) : Math.sinh(r * t)) / r
            const fall = Math.exp(-a * t)
            const v = speed
            const next = fall * (x * co + (v + a * x) * si)
            speed = fall * (v * co - (stiffness * x + a * v) * si)
            if (Math.abs(next) < 0.001 && Math.abs(speed) < 0.02) {
                speed = 0
                value = target
                stop()
            } else {
                value = target + next
            }
        }
    }
    ControlsSpring { id: fadeSpring }
    ControlsSpring { id: moveSpring }
    ControlsSpring { id: floatSpring }
    Timer {
        id: floatWait
        interval: 150
        onTriggered: floatSpring.go(1, 300, 40)
    }
    onSpringHiddenChanged: {
        const to = springHidden ? 0 : 1
        fadeSpring.go(to, springHidden ? 986 : 300, springHidden ? 62 : 40)
        moveSpring.go(to, 300, 40)
        if (springHidden) {
            floatWait.stop()
            floatSpring.go(0, 986, 62)
        } else {
            floatWait.restart()
        }
    }
    Behavior on phoneControlsAlpha {
        enabled: root.isPhoneLandscape || root.isTvos || root.isOldMac || root.bleedArtwork
        NumberAnimation { duration: root.immersiveIdle ? 700 : root.isOldMac ? 500 : 300; easing.type: Easing.InOutQuad }
    }
    // The title, artist and menu, which stay in the other layouts.
    // On macOS 15 the buttons take the place of the title and artist while the pointer moves.
    readonly property real immersiveAlpha: isMacos || isIpados ? phoneControlsAlpha
        : isOldMac ? 1.0 - phoneControlsAlpha : 1.0
    property var menuExtras: []
    property bool lyricsAvailable: true

    // The progress bar and the times, which stay on macOS 15.
    readonly property real barAlpha: isOldMac ? 1.0 : phoneControlsAlpha

    // The full-screen player of macOS 15: margins of 12% of the window's width, a cover 31% wide
    // in the middle of its height, and one centred block under it. Text and gaps come in four
    // sizes. Without lyrics the cover takes all the room between the margins.
    readonly property int oldStep: width < 1320 ? 0 : width < 1680 ? 1 : width < 2000 ? 2 : 3
    readonly property real oldGap: [30, 40, 48, 56][oldStep]
    readonly property real oldText: [13, 17, 20, 24][oldStep]
    readonly property real oldMargin: width * 0.12
    readonly property real oldBlockH: oldGap + 47 + oldText * 2.6
    // The text under it has to fit as well, which matters in low windows.
    readonly property real oldArtRoom: Math.max(100, Math.min(height - 2 * oldMargin, height - 2 * (oldBlockH + 6)))
    readonly property real oldArtBeside: Math.min(width * 0.31, oldArtRoom)
    readonly property real oldArtAlone: Math.min(width - 2 * oldMargin, oldArtRoom)
    readonly property real oldArtSize: oldArtBeside + (oldArtAlone - oldArtBeside) * slideProgress
    readonly property real oldArtMid: oldMargin + width * 0.155
        + (width * 0.5 - oldMargin - width * 0.155) * slideProgress
    // 20 pt in from the cover on both sides.
    readonly property real oldBarX: Math.round(oldArtMid - oldArtSize / 2 + 20)
    readonly property real oldBarW: Math.round(Math.max(120, oldArtSize - 40))
    readonly property real oldRowMid: progressTopY + progressHeight / 2 + 31.5

    // iPadOS two-column landscape metrics (scales down cleanly on short phone landscape)
    // Proportions follow Apple Music on iPad, measured against the artwork's side A:
    // below the artwork, title centre at 0.130 A, artist 0.176 A, progress bar 0.232 A,
    // times 0.271 A, transport 0.340 A, volume 0.447 A; text about 0.0376 A.
    readonly property real ipadMargin: Math.max(18, height * 0.10)
    readonly property real ipadArtSize: Math.min(width * 0.34, Math.max(110, (height - 2 * ipadMargin) / 1.5))
    readonly property real ipadTitleSize: Math.max(15, ipadArtSize * 0.0376)
    readonly property real ipadArtistSize: Math.max(14, ipadArtSize * 0.0366)
    readonly property real ipadMetaGap: Math.max(10, ipadArtSize * 0.13 - ipadTitleSize * 0.62)
    readonly property real ipadBottomStackH: ipadArtSize * 0.5
    readonly property real ipadColLeft: (width * 0.43 - ipadArtSize) / 2
    // The AirPlay icon under the volume bar, starting where the progress bar does while the
    // lyrics are open. It stays there when the column moves to the middle. Without the
    // volume bar it takes its place.
    readonly property real ipadAirplaySize: Math.max(18, ipadArtSize * 0.035)
    readonly property real ipadAirplayX: ipadColLeft + ipadAirplaySize / 2
    readonly property real ipadAirplayY: Math.min(height - 24,
        inlineVolumeBar.y + inlineVolumeBar.height / 2 + (appSettings.volumeShown ? Math.max(34, ipadArtSize * 0.118) : 0))
    readonly property real ipadArtTop: Math.max(ipadMargin, (height - (ipadArtSize + ipadBottomStackH)) / 2)
    readonly property real ipadArtBottom: ipadArtTop + ipadArtSize

    // tvOS layout metrics
    readonly property real tvArtSize: Math.min(width * 0.2725, height * 0.49)
    readonly property real tvArtLeft: width * 0.078
    readonly property real tvTitleSize: Math.max(14, height * 0.025)
    readonly property real tvArtistSize: Math.max(13, height * 0.025)
    readonly property real tvTitleGap: height * 0.016
    readonly property real tvGroupHeight: tvArtSize + tvTitleGap + (tvMetaCol.height > 0 ? tvMetaCol.height : (tvTitleSize * 1.35 + tvArtistSize * 1.35))
    // The cover steps up to make room while the controls are showing; the lyrics stay put.
    readonly property real tvArtTop: Math.max(24, (height - tvGroupHeight) / 2 - height * (0.023 + 0.0385 * phoneControlsAlpha))
    // Apple's TV app: 64 pt buttons on a 1080 pt screen. Ours sit 24 pt apart.
    readonly property real tvControlSize: Math.max(32, height * 64 / 1080)
    readonly property real tvControlGap: height * 0.022

    // Unified artwork geometry
    readonly property real artworkSize: {
        if (isIos) return iosExpandedArtSize + (iosCompactArtSize - iosExpandedArtSize) * iosCompactProgress
        if (isPhoneLandscape) return phoneArtSize
        if (isIpados) return ipadArtSize
        if (isTvos) return tvArtSize
        if (isOldMac) return oldArtSize
        return Math.min(height * theme.artworkRatio, width * 0.42)
    }
    readonly property real artworkCenterX: width * theme.artworkCenterXRatio
    readonly property real artworkLeft: {
        if (isIos) return iosExpandedArtLeft + (iosCompactArtLeft - iosExpandedArtLeft) * iosCompactProgress
        if (isPhoneLandscape) return phoneArtLeft
        if (isIpados) return ipadColLeft
        if (isTvos) return tvArtLeft
        if (isOldMac) return oldArtMid - oldArtSize / 2
        return artworkCenterX - artworkSize / 2
    }
    readonly property real artworkRight: artworkLeft + artworkSize
    readonly property real artworkTop: {
        if (isIos) return iosExpandedArtTop + (iosCompactArtTop - iosExpandedArtTop) * iosCompactProgress
        if (isPhoneLandscape) return phoneArtTop
        if (isIpados) return ipadArtTop
        if (isTvos) return tvArtTop
        if (isOldMac) return (height - oldArtSize) / 2
        return height * theme.artworkTopRatio
    }
    readonly property real artworkRadius: {
        if (isIos) return 13.5 + (10 - 13.5) * iosCompactProgress
        if (isPhoneLandscape) return 10 * phoneUnit
        if (isIpados) return 10
        if (isTvos) return height * 0.018
        if (isOldMac) return 12
        return height * theme.artifactRadiusRatio
    }

    readonly property real titleSize: {
        if (isIos) return 17
        if (isPhoneLandscape) return phoneTitleSize
        if (isIpados) return ipadTitleSize
        if (isTvos) return tvTitleSize
        if (isOldMac) return oldText
        return Math.max(15, height * theme.titleSizeRatio)
    }
    readonly property real artistSize: {
        if (isIos) return 17
        if (isPhoneLandscape) return phoneArtistSize
        if (isIpados) return ipadArtistSize
        if (isTvos) return tvArtistSize
        if (isOldMac) return oldText
        return Math.max(14, height * theme.artistSizeRatio)
    }
    readonly property real iosTitleScale: isIos ? iosExpandedTitleSize / 17 : 1.0
    readonly property real iosArtistScale: isIos ? iosExpandedArtistSize / 17 : 1.0
    function _smooth(a, b, x) {
        const t = Math.max(0, Math.min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
    readonly property real iosExpandedMetaAlpha: isIos ? _bigMetaAlpha : 1.0
    readonly property real iosCompactMetaAlpha: isIos ? _smallMetaAlpha : 0.0
    // The star and the dots belong to whichever is showing, and glide between the two.
    readonly property real iosSmallMix: _smallMetaAlpha + _bigMetaAlpha > 0
        ? _smallMetaAlpha / (_smallMetaAlpha + _bigMetaAlpha) : iosCompact ? 1 : 0
    // How far each block is from its own place. Both are always at the same height.
    readonly property real iosMetaTravel: iosCompactTitleY - iosExpandedTitleY
    readonly property real iosExpandedMetaDY: iosMetaTravel * iosMetaProgress
    readonly property real iosCompactMetaDY: -iosMetaTravel * (1.0 - iosMetaProgress)
    readonly property real timeSize: {
        if (isIos) return 12
        if (isPhoneLandscape) return Math.max(11, 12 * phoneUnit)
        if (isIpados) return Math.max(11, ipadArtSize * 0.0215)
        if (isTvos) return Math.max(11, height * 0.021)
        if (isOldMac) return 13
        return Math.max(10, height * theme.timeSizeRatio)
    }

    readonly property real titleBaseline: height * theme.titleBaselineRatio
    readonly property real artistBaseline: height * theme.artistBaselineRatio
    readonly property real timeBaseline: height * theme.timeBaselineRatio

    readonly property real progressTopY: {
        if (isIos) return height * 0.6585
        if (isPhoneLandscape) return phoneArtTop + phoneArtSize * 0.351 - progressHeight / 2
        if (isIpados) return Math.max(ipadArtBottom + ipadArtSize * 0.226, artistY + artistSize * 1.28 + 10)
        if (isTvos) return height * 0.8385
        if (isOldMac) return Math.round(artworkTop + artworkSize + oldGap + 34)
        return Math.max(artistY + artistSize * 1.35 + 10, height * theme.progressTopRatio)
    }
    readonly property real progressHeight: isOldMac ? 4 : isTvos ? Math.max(5, height * 0.013)
        : isIpados
        ? Math.max(5, ipadArtSize * 0.0135)
        : isPhoneLandscape ? Math.max(5, 6 * phoneUnit)
        : isIos ? Math.max(4, height * 0.008)
            : Math.max(4, height * theme.progressHeightRatio)

    readonly property real metadataSize: {
        if (isIos) return 44
        if (isPhoneLandscape) return Math.max(40, Math.round(44 * phoneUnit))
        if (isIpados) return 28
        if (isTvos) return tvControlSize
        if (isOldMac) return 28
        return Math.max(19, height * 0.025)
    }

    // The star stands left of the dots. Apple TV and macOS 15 have it in the menu.
    readonly property bool starShows: !isTvos && !isOldMac && appSettings.starShown
    readonly property real starRoom: !starShows ? 0 : isIos ? 49 : isPhoneLandscape ? 49 * phoneUnit
        : metadataSize + Math.max(4, metadataSize * 0.22)

    // Where the cover is on screen, for scenes that open out of it.
    readonly property rect coverRect: Qt.rect(artworkGroup.shownX, artworkGroup.shownY,
                                              artworkGroup.shownSize, artworkGroup.shownSize)
    // Immersive artwork beside the lyrics runs into the window's corner.
    readonly property real coverCornered: bleedProgress * (1.0 - openProgress)

    // Slide to center when lyrics are hidden (macOS, iPadOS, tvOS)
    property real slideProgress: 0
    // How far immersive artwork has opened to the whole window. In iPhone landscape the controls
    // are beside the cover, so it stays as it is and only a wide photo fills the window.
    readonly property real openProgress: isPhoneLandscape ? slideProgress * wideArt.mix : slideProgress
    NumberAnimation {
        id: slideAnim
        target: root
        property: "slideProgress"
        duration: root.theme.toggleDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
    }
    // Immersive artwork fills the window, so it moves on a slower spring that starts gently
    // and can be turned around halfway.
    property bool _settled: false
    onLyricsVisibleChanged: {
        if (!_settled)
            return
        const target = lyricsVisible ? 0 : 1
        slideAnim.stop()
        if (bleedArtwork) {
            slideGlide.go(target)
            return
        }
        slideGlide.halt()
        slideAnim.to = target
        slideAnim.start()
    }
    // Moves one of the numbers here on that spring.
    component Glide: FrameAnimation {
        required property Item host
        required property string name
        property var spring: null
        property real response: 0.7
        function go(target) {
            if (spring)
                Springs.retargetAnalyticalSpring(spring, target, response, 1.0)
            else
                spring = Springs.makeAnalyticalSpring(host[name], target, response, 1.0)
            running = true
        }
        function halt() {
            spring = null
            running = false
        }
        onTriggered: {
            const s = spring
            if (!s) { running = false; return }
            Springs.stepAnalyticalSpring(s, Math.min(frameTime, 0.05))
            const done = Springs.isAnalyticalSettled(s, 0.0005, 0.002)
            host[name] = done ? s.target : s.value
            if (done)
                halt()
        }
    }
    Glide { id: slideGlide; host: root; name: "slideProgress" }
    Glide { id: bleedGlide; host: root; name: "bleedProgress" }
    // Without lyrics, a cover whose subject runs off one side sits against that side of the
    // window: -1 left, 0 centred, 1 right.
    // Not in iPhone landscape: the controls take the right side, so every cover stays on the left.
    property real artLean: 0
    readonly property real wantedLean: nowPlaying.artworkLean || 0
    readonly property bool _leanShows: !isPhoneLandscape && _settled && slideProgress > 0.01 && bleedProgress > 0.01 && wideArt.mix < 0.99
    onWantedLeanChanged: {
        if (!_leanShows)
            _setLean()
        else
            Qt.callLater(_checkLean)
    }
    // Asked for directly: a cover that is still in memory leaves before wantedLean has updated.
    function _leanNow() { return nowPlaying.artworkLean || 0 }
    function _setLean() {
        leanGlide.halt()
        artLean = _leanNow()
    }
    // Whatever happened on the way, a cover at rest ends up where it belongs.
    function _checkLean() {
        if (!coverImage.busy && !windowMelt.visible && !leanGlide.running && artLean !== _leanNow())
            leanGlide.go(_leanNow())
    }
    // The new cover is about to melt over the old one. If it goes elsewhere, the whole window
    // melts instead, so neither of them is dragged across it.
    function _coverLeaving() {
        if (artLean === _leanNow() && !leanGlide.running)
            return
        if (!_leanShows)
            _setLean()
        else if (slideProgress > 0.98 && bleedProgress > 0.98 && width > height && !windowMelt.visible)
            windowMelt.begin()
        else
            leanGlide.go(_leanNow())
    }
    Glide { id: leanGlide; host: root; name: "artLean"; response: 1.1 }
    readonly property real slideOffsetX: {
        if (isMacos) return width * 0.25 * slideProgress
        if (isIpados) return (width * 0.5 - ipadColLeft - ipadArtSize / 2) * slideProgress
        if (isTvos) return (width * 0.5 - tvArtLeft - tvArtSize / 2) * slideProgress
        return 0
    }
    readonly property real columnSlideX: (isMacos || isIpados) ? slideOffsetX : 0
    readonly property real albumSlideX: isTvos ? slideOffsetX : columnSlideX

    // Title & artist computed positions (synchronized with iosCompactProgress)
    // Marquee labels extend this far past the text column on each side; the
    // scrolling text fades out over it.
    readonly property real marqueeInset: 16
    readonly property bool phoneText: isIos || isPhoneLandscape
    readonly property real titleX: {
        if (isIos) return iosInset
        if (isPhoneLandscape) return phoneRightX
        if (isIpados) return ipadColLeft + columnSlideX
        if (isTvos) return tvArtLeft + albumSlideX
        if (isOldMac) return oldBarX
        return artworkLeft + columnSlideX
    }
    readonly property real titleW: {
        if (isIos) return Math.max(100, (iosInset + iosContentW - 39 - starRoom - marqueeInset - titleX) / Math.max(0.5, iosTitleScale))
        if (isPhoneLandscape) return Math.max(100, phoneRightW - 48 * phoneUnit - starRoom)
        if (isIpados) return Math.max(100, ipadArtSize - 36 - starRoom)
        if (isTvos) return tvArtSize
        if (isOldMac) return oldBarW
        return Math.max(80, artworkSize - metadataSize - 8 - starRoom)
    }
    readonly property real titleY: {
        if (isIos) return iosExpandedTitleY + iosExpandedMetaDY
        if (isPhoneLandscape) // Without an artist the title sits in the middle of the header.
            return phoneHeaderMid - phoneTitleSize * 0.62 - (shownArtist.length > 0 ? phoneLinePitch / 2 : 0)
        if (isIpados) return ipadArtBottom + ipadMetaGap
        if (isTvos) return tvArtTop + tvArtSize + tvTitleGap
        if (isOldMac) return progressTopY + progressHeight + 8
        return Math.max(artworkTop + artworkSize + 14, titleBaseline - titleSize * 0.8554)
    }
    readonly property real artistY: {
        if (isIos) return iosExpandedArtistY + iosExpandedMetaDY
        if (isPhoneLandscape) return phoneHeaderMid - phoneArtistSize * 0.62 + phoneLinePitch / 2
        if (isIpados) return titleY + titleSize * 1.24 + 1
        if (isTvos) return titleY + titleSize * 1.3
        if (isOldMac) return titleY + titleSize * 1.25
        return Math.max(titleY + titleSize * 1.24, artistBaseline - artistSize * 0.8554)
    }

    readonly property bool bleedArtwork: appSettings.bleedArtwork && (isMacos || isOldMac || isIpados || isTvos || isPhoneLandscape)
    property real bleedProgress: 0
    // Turning the phone swaps the whole layout at once, so the picture doesn't glide in or out.
    property string _bleedStyle: ""
    function _noteStyle() { _bleedStyle = uiStyle }
    onUiStyleChanged: Qt.callLater(_noteStyle)
    onBleedArtworkChanged: {
        if (!_settled)
            return
        const phone = ["ios", "phone_landscape"]
        if (_bleedStyle !== uiStyle && phone.includes(_bleedStyle) && phone.includes(uiStyle)) {
            bleedGlide.halt()
            bleedProgress = bleedArtwork ? 1 : 0
        } else {
            bleedGlide.go(bleedArtwork ? 1 : 0)
        }
    }
    // The card's edges go soft early on the way, and get crisp late on the way back.
    readonly property real bleedSoftness: _smooth(0.0, 0.4, bleedProgress)

    // Animated artwork (square for macOS/iPadOS/tvOS/landscape iOS, tall extended for portrait iOS)
    // Keep the video fetched & loaded while toggling lyrics; only pause playback once compact.
    readonly property string desiredAnimatedAspect: (isIos && width <= height) ? "tall" : "square"
    readonly property bool fetchAnimatedArt: hasMultimedia && appSettings.animatedCovers
    readonly property bool wantAnimatedArt: hasMultimedia && (appSettings.animatedCovers || animatedArtProvider.custom)
    HeldVideo { id: heldVideo; nowPlaying: root.nowPlaying }
    readonly property bool playAnimatedArt: wantAnimatedArt && (!iosCompact || iosCompactProgress < 0.995)
    readonly property bool animatedVideoReady: animArtLoader.item ? Boolean(animArtLoader.item.ready) : false
    readonly property real animatedFrameAspect: animArtLoader.item ? animArtLoader.item.frameAspect : 1
    readonly property bool supportsExtendedArt: isIos && (width > height || animatedFrameAspect < 0.99)
    readonly property bool extendedAnimatedArt: supportsExtendedArt && animatedVideoReady && !heldVideo.leaving
    // Crossfades the extended animated artwork in when a track's video first becomes ready;
    // collapse/uncollapse itself is driven exclusively by iosCompactProgress.
    property real extendedReadyMix: extendedAnimatedArt ? 1.0 : 0.0
    Behavior on extendedReadyMix {
        NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
    }

    function syncAnimatedArt() {
        if (!animatedArtProvider)
            return
        animatedArtProvider.request(
            nowPlaying.title,
            nowPlaying.artist,
            nowPlaying.album,
            nowPlaying.duration,
            desiredAnimatedAspect,
            fetchAnimatedArt)
    }
    readonly property bool fetchWideArt: bleedArtwork && appSettings.wideArtwork
    onFetchWideArtChanged: syncWideArt()
    function syncWideArt() {
        wideArtProvider.request(nowPlaying.title, nowPlaying.artist, nowPlaying.album,
                                nowPlaying.duration, fetchWideArt)
    }

    onFetchAnimatedArtChanged: syncAnimatedArt()
    onDesiredAnimatedAspectChanged: syncAnimatedArt()
    Component.onCompleted: {
        slideProgress = lyricsVisible ? 0 : 1
        bleedProgress = bleedArtwork ? 1 : 0
        _setLean()
        _noteStyle()
        _placeCompact()
        _settled = true
        syncAnimatedArt()
        syncWideArt()
    }

    Connections {
        target: root.nowPlaying
        function onTrackChanged() {
            root.syncAnimatedArt()
            root.syncWideArt()
        }
    }
    Connections {
        target: songFiles
        function onChanged(kind) { if (kind !== "lyrics") { root.syncAnimatedArt(); root.syncWideArt() } }
    }

    // Portrait iOS extended animated artwork morph layer:
    // Scales uniformly at full viewport aspect from (0, 0, W, H) down onto the
    // compact square cover's top-left (t * artX, t * artY) with border radius
    // matching the window corner radius, staying fully opaque through the first
    // half (t <= 0.5) and fading smoothly over the second half (t: 0.5 -> 1.0).
    Item {
        id: extendedMorphLayer
        readonly property real t: Springs.clamp(root.iosCompactProgress, 0.0, 1.0)
        readonly property real morphScale: 1.0 - t + t * (root.artworkSize / Math.max(1, root.width))
        readonly property real morphAlpha: Springs.clamp(2.0 - 2.0 * t, 0.0, 1.0) * root.extendedReadyMix
        readonly property real windowRadius: root.appWindow
            ? (root.appWindow.displayCornerRadius / Math.max(0.01, root.appWindow.uiScale))
            : 0.0

        x: t * root.artworkLeft
        y: t * root.artworkTop
        width: root.width
        height: root.height
        transformOrigin: Item.TopLeft
        scale: morphScale
        opacity: morphAlpha
        visible: root.isIos && root.supportsExtendedArt && opacity > 0.001

        layer.enabled: visible && t > 0.001 && windowRadius > 0.1
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
            blending: true
            property vector2d size: Qt.vector2d(Math.max(1, extendedMorphLayer.width), Math.max(1, extendedMorphLayer.height))
            property real radius: extendedMorphLayer.windowRadius
            property real bleedProgress: 0.0
            property real fadeX: 0.0
            property real fadeStart: 0.0
        }

        Item {
            id: extendedMorphContent
            anchors.fill: parent
        }

        // Extended animated artwork bottom shade (scales & fades with the morphing card)
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.24; color: "transparent" }
                GradientStop { position: 0.58; color: "#29000000" }
                GradientStop { position: 1.0; color: "#61000000" }
            }
        }
    }

    // Immersive artwork with lyrics hidden: the whole cover at full window height, its
    // mirrored sides blurring out to the window edges, and a shade under the controls.
    // It takes over from the cover beside the lyrics while both look the same, then opens up
    // around it to the whole window. Turning immersive artwork on does the same from the card.
    Item {
        id: immersiveLayer
        parent: root.immersiveHost || root
        anchors.fill: parent
        opacity: root._smooth(0.0, 0.05, root.bleedProgress)
            * Math.max(root._smooth(0.0, 0.04, root.openProgress), 1.0 - root._smooth(0.93, 1.0, root.bleedProgress))
        visible: opacity > 0.001

        readonly property real opened: root._smooth(0.02, 0.94, root.openProgress) * root._smooth(0.0, 0.94, root.bleedProgress)
        readonly property real density: Math.min(Screen.devicePixelRatio * appSettings.uiScale, 4096 / Math.max(1, width))
        layer.enabled: visible && opened < 1
        layer.smooth: true
        layer.textureSize: Qt.size(Math.max(1, Math.round(width * density)), Math.max(1, Math.round(height * density)))
        layer.effect: ShaderEffect {
            property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
            property real artLeft: artworkGroup.shownX
            property real artTop: artworkGroup.shownY
            property real artSize: artworkGroup.shownSize
            property real open: immersiveLayer.opened
            // Out of a card it opens to all sides alike. Beside the lyrics it goes for the
            // window's corner first, so the cover never shows an edge on its way there.
            property real begin: 0.45 - 0.47 * root.bleedProgress * root.openProgress
                - 1.5 * root._smooth(0.0, 0.35, root.bleedProgress) * (1.0 - root.openProgress)
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/immersive_open.frag.qsb"
        }

        ExtendedArtwork {
            id: extendedArt
            anchors.fill: parent
            texture: immersiveBlur.texture
            wide: root.width > root.height
            visible: wideArt.opacity < 1
            // Out of focus just before the photo appears over it.
            soften: root._smooth(0.0, 0.6, wideArt.mix) * root._smooth(0.08, 0.5, root.slideProgress)
                * root._smooth(0.05, 0.5, root.bleedProgress)
            // Follows the cover while it moves between its two places.
            artLeft: artworkGroup.shownX
            artTop: artworkGroup.shownY
            artSize: artworkGroup.shownSize
            widen: immersiveLayer.opened
        }

        // From the old cover's window to the new one's, when they sit in different places.
        ShaderEffect {
            id: windowMelt
            anchors.fill: parent
            visible: false
            opacity: extendedArt.visible ? 1 : 0
            property bool waiting: false
            function begin() {
                seed = Math.random() * 50
                progress = 0
                waiting = true
                visible = true
                oldWindow.scheduleUpdate() // or it still holds the picture from last time
                grabTimeout.restart()
            }
            // The old picture is kept: everything under it can change at once.
            function proceed() {
                if (!waiting)
                    return
                waiting = false
                grabTimeout.stop()
                coverImage.finish()
                root._setLean()
                windowMeltRun.restart()
            }
            property real progress: 0
            property real seed: 0
            property var from: oldWindow
            property var to: newWindow
            property vector2d fromCrop: Qt.vector2d(1, 1)
            property vector2d toCrop: Qt.vector2d(1, 1)
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/cover_melt.frag.qsb"

            Timer { id: grabTimeout; interval: 150; onTriggered: windowMelt.proceed() }
            NumberAnimation {
                id: windowMeltRun
                target: windowMelt
                property: "progress"
                from: 0
                to: 1
                duration: coverImage.duration
                easing.type: Easing.InOutSine
                onFinished: {
                    windowMelt.visible = false
                    Qt.callLater(root._checkLean)
                }
            }
        }
        ShaderEffectSource {
            id: oldWindow
            visible: false
            live: false
            sourceItem: windowMelt.visible ? extendedArt : null
            onScheduledUpdateCompleted: windowMelt.proceed()
        }
        ShaderEffectSource {
            id: newWindow
            visible: false
            sourceItem: windowMelt.visible ? extendedArt : null
            hideSource: windowMelt.visible
        }

        WideArtwork {
            id: wideArt
            anchors.fill: parent
            source: root.width > root.height ? wideArtProvider.url : ""
            open: root._smooth(0.2, 0.97, root.slideProgress) * root._smooth(0.2, 0.97, root.bleedProgress)
        }

        Rectangle {
            anchors.fill: parent
            // On macOS 15 there is always something at the bottom: the title or the buttons.
            opacity: (root.isOldMac ? 1.0 : root.immersiveAlpha) * root._smooth(0.0, 0.8, root.openProgress) * root._smooth(0.1, 0.9, root.bleedProgress)
            gradient: Gradient {
                // Under the controls: at the bottom, or on the right in iPhone landscape.
                orientation: root.isPhoneLandscape ? Gradient.Horizontal : Gradient.Vertical
                GradientStop { position: 0.0; color: "transparent" }
                // Eased in: a straight ramp shows a line where it starts on bright pictures.
                GradientStop { position: 0.20; color: "transparent" }
                GradientStop { position: 0.30; color: "#08000000" }
                GradientStop { position: 0.40; color: "#1c000000" }
                GradientStop { position: 0.50; color: "#38000000" }
                GradientStop { position: 0.60; color: "#54000000" }
                GradientStop { position: 0.70; color: "#6c000000" }
                GradientStop { position: 0.84; color: "#8c000000" }
                GradientStop { position: 1.0; color: "#a8000000" }
            }
        }
    }

    Item {
        id: artworkGroup
        objectName: "artworkGroup"
        readonly property real baseX: root.artworkLeft + root.albumSlideX
        // Immersive art is always the whole square cover. Beside the lyrics it sits in the
        // top-left corner; hiding them moves it to where the extended art draws it.
        // In iPhone landscape nothing is under it, so it takes the height up to the column.
        readonly property real bleedSide: root.isPhoneLandscape ? Math.min(root.height, root.phoneRightX)
            : Math.min(root.width * (root.isIpados || root.isOldMac ? 0.49 : 0.54), root.height * 0.78)
        readonly property real fullSide: root.isPhoneLandscape ? bleedSide : Math.min(root.width, root.height)
        // Leaves its corner a moment after the full-window picture is there to cover the gap.
        readonly property real travel: 1.06 * root.openProgress * root.openProgress / (Math.abs(root.openProgress) + 0.06)
        readonly property real bleedX: root.isPhoneLandscape ? 0 : (root.width - fullSide) / 2 * (1.0 + root.artLean) * travel
        readonly property real bleedW: bleedSide + (fullSide - bleedSide) * travel
        readonly property real bleedH: bleedW
        // Between the card and the corner, landing a moment before the switch is complete.
        readonly property real unbled: 1.0 - root.bleedProgress
        readonly property real growth: 1.0 - 1.06 * unbled * unbled / (Math.abs(unbled) + 0.06)
        readonly property real stdX: baseX + (bleedX - baseX) * growth
        readonly property real stdY: root.artworkTop * (1.0 - growth)
        readonly property real stdW: root.artworkSize + (bleedW - root.artworkSize) * growth
        readonly property real stdH: root.artworkSize + (bleedH - root.artworkSize) * growth
        // Where it really shows: a paused cover is drawn smaller.
        readonly property real shownSize: stdW * scale
        readonly property real shownX: stdX + (stdW - shownSize) / 2
        readonly property real shownY: stdY + (stdW - shownSize) / 2

        x: stdX
        y: stdY
        width: stdW
        height: stdH
        // When full-screen extended animated artwork is active on portrait iOS,
        // crossfade the square cover in linearly with t (0 -> 1) on top of the
        // shrinking extended canvas so it arrives cleanly as the compact thumbnail.
        opacity: (root.isIos && root.supportsExtendedArt)
            ? (1.0 - root.extendedReadyMix * (1.0 - Springs.clamp(root.iosCompactProgress, 0.0, 1.0)))
            : 1.0 - root._smooth(0.15, 0.5, root.bleedProgress) * root._smooth(0.06, 0.22, root.openProgress)

        property real springVelocity: 0
        property bool moving: false
        property real playbackScale: 1
        readonly property real flatScaleMix: root.isTvos || root.isOldMac
            ? 1.0
            : Math.max(root.bleedProgress, root.extendedReadyMix, root.isIos ? root.iosCompactProgress : 0.0)
        readonly property real restScale: root.pausedScale + (1.0 - root.pausedScale) * (playbackScale - 0.73) / 0.27
        scale: restScale + (1.0 - restScale) * flatScaleMix
        Component.onCompleted: playbackScale = root.nowPlaying.playing ? 1 : 0.73
        Connections {
            target: root.nowPlaying
            function onPlayingChanged() {
                artworkGroup.moving = true
            }
        }
        FrameAnimation {
            running: root.visible && artworkGroup.moving
            onTriggered: {
                const sample = Motion.artworkStep(artworkGroup.playbackScale, artworkGroup.springVelocity,
                                                  root.nowPlaying.playing, frameTime)
                artworkGroup.playbackScale = sample.value
                artworkGroup.springVelocity = sample.velocity
                artworkGroup.moving = sample.moving
            }
        }
        readonly property real shadowProgress: Math.max(0, (playbackScale - 0.73) / 0.27)
        readonly property real shadowUnit: (root.isIos ? 1 - 0.5 * root.iosCompactProgress : root.artworkRadius / 10) / Math.max(0.5, scale)
        readonly property real effectiveRadius: root.artworkRadius * (1.0 - root.bleedProgress)
        readonly property real surfaceAlphaMask: 1.0 - root.bleedSoftness

        SoftShadow {
            anchors.fill: parent
            visible: artworkGroup.surfaceAlphaMask > 0.01 && !root.isTvos
            offsetY: root.isOldMac ? 5 : (4 + 12 * artworkGroup.shadowProgress) * artworkGroup.shadowUnit
            radius: artworkGroup.effectiveRadius
            blur: root.isOldMac ? 10 : (16 + 48 * artworkGroup.shadowProgress) * artworkGroup.shadowUnit
            spread: 0
            color: root.isOldMac ? Qt.rgba(0, 0, 0, 0.1 * artworkGroup.surfaceAlphaMask) : Qt.rgba(0, 0, 0, (0.15 + 0.3 * artworkGroup.shadowProgress) * artworkGroup.surfaceAlphaMask)
        }

        // The art's own blurred colours, spreading past its edges (immersive artwork).
        ShaderEffect {
            readonly property var source: immersiveBlur.texture
            readonly property vector2d extent: Qt.vector2d(1.75, 1.42)
            readonly property real levels: Math.log2(Math.max(1, Math.min(immersiveBlur.texture.textureSize.width,
                                                                         immersiveBlur.texture.textureSize.height)))
            width: parent.width * extent.x
            height: parent.height * extent.y
            visible: root.bleedProgress > 0.001
            property real boxed: 1.0 - root.bleedProgress
            opacity: root.bleedProgress * (1.0 - root._smooth(0.0, 0.4, root.openProgress))
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/immersive_glow.frag.qsb"
            // All low detail: draw it small, and only again when the art changes.
            layer.enabled: visible
            layer.smooth: true
            layer.textureSize: Qt.size(Math.max(1, Math.ceil(width / 2)), Math.max(1, Math.ceil(height / 2)))
        }

        Item {
            id: artworkSurface
            anchors.fill: parent
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                blending: true
                property vector2d size: Qt.vector2d(Math.max(1, artworkSurface.width), Math.max(1, artworkSurface.height))
                property real radius: artworkGroup.effectiveRadius
                property real bleedProgress: root.bleedSoftness
                property real fadeX: root.bleedSoftness
                property real fadeStart: root.bleedSoftness * (1.0 - root._smooth(0.6, 1.0, root.bleedProgress))
            }

            // Cover art and animated cover, fed to the immersive artwork blur.
            Item {
                id: artSource
                anchors.fill: parent

                CoverImage {
                    id: coverImage
                    onBusyChanged: if (!busy) Qt.callLater(root._checkLean)
                    anchors.fill: parent
                    source: root.nowPlaying.artwork
                    onLeaving: { heldVideo.release(); root._coverLeaving() }
                }

                Loader {
                    id: animArtLoader
                    parent: root.supportsExtendedArt ? extendedMorphContent : artSource
                    x: 0
                    y: 0
                    width: parent ? parent.width : 0
                    height: parent ? parent.height : 0
                    opacity: heldVideo.fade * ((!root.isIos || root.supportsExtendedArt)
                        ? 1.0
                        : Springs.clamp(2.0 - 2.0 * root.iosCompactProgress, 0.0, 1.0))
                    active: root.wantAnimatedArt && heldVideo.url.length > 0
                    source: "AnimatedArtworkLayer.qml"
                    onLoaded: {
                        item.videoUrl = Qt.binding(function () { return heldVideo.url })
                        item.active = Qt.binding(function () { return root.wantAnimatedArt })
                        item.playing = Qt.binding(function () { return root.playAnimatedArt })
                        item.extendedArtwork = Qt.binding(function () { return root.supportsExtendedArt })
                        item.extendedMix = Qt.binding(function () { return root.supportsExtendedArt ? 1.0 : 0.0 })
                    }
                }
            }

            // Immersive artwork: the art stays sharp near its top-left and
            // gets blurrier toward the bottom and right, where it fades into
            // the backdrop.
            ImmersiveArtworkBlur {
                id: immersiveBlur
                anchors.fill: parent
                visible: root.bleedProgress > 0.001
                sourceItem: artSource
                strength: root.bleedProgress
                radiusMax: Math.max(16, width * 0.05)
                rampX: root.bleedProgress
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.iosCompact || (root.isPhoneLandscape && root.lyricsVisible)
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.toggleLyrics()
        }
    }

    property bool explicit: false

    MarqueeLabel {
        id: titleMarquee
        badgeSize: root.explicit ? Math.round(root.titleSize * 0.8) : 0
        visible: !root.isTvos
        x: root.titleX - inset * scale
        y: root.titleY
        width: root.titleW + 2 * inset
        inset: root.marqueeInset
        syncGroup: [artistMarquee]
        height: Math.ceil(root.titleSize * 1.35)
        transformOrigin: Item.TopLeft
        scale: root.iosTitleScale
        opacity: root.iosExpandedMetaAlpha * root.immersiveAlpha
        centered: root.isOldMac
        text: root.shownTitle
        changeKey: root.nowPlaying.title + "\n" + root.nowPlaying.artist
        changeAtOnce: root.isIos || root.isPhoneLandscape
        fontFamily: root.theme.fontFamily
        pixelSize: root.titleSize
        weight: root.isOldMac ? Font.Bold : root.isIos ? Font.DemiBold : Font.Medium
        color: "#ffffff"
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Math.max(1, scale) * Screen.devicePixelRatio * appSettings.uiScale)),
            Math.max(1, Math.ceil(height * Math.max(1, scale) * Screen.devicePixelRatio * appSettings.uiScale)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    MarqueeLabel {
        id: artistMarquee
        visible: !root.isTvos
        x: root.titleX - inset * scale
        y: root.artistY
        width: root.titleW + 2 * inset
        inset: root.marqueeInset
        syncGroup: [titleMarquee]
        height: Math.ceil(root.artistSize * 1.35)
        transformOrigin: Item.TopLeft
        scale: root.iosArtistScale
        opacity: root.iosExpandedMetaAlpha * root.immersiveAlpha
        centered: root.isOldMac
        text: root.isOldMac && root.shownArtist.length > 0 && root.nowPlaying.album
            ? root.shownArtist + " — " + root.nowPlaying.album : root.shownArtist
        changeKey: root.nowPlaying.title + "\n" + root.nowPlaying.artist
        changeAtOnce: root.isIos || root.isPhoneLandscape
        changeDelay: 70
        fontFamily: root.theme.fontFamily
        pixelSize: root.artistSize
        weight: root.isIos || root.isPhoneLandscape ? Font.Normal : Font.Medium
        color: root.isOldMac ? "#8cffffff" : root.phoneText ? "#77ffffff" : "#66ffffff"
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Math.max(1, scale) * Screen.devicePixelRatio * appSettings.uiScale)),
            Math.max(1, Math.ceil(height * Math.max(1, scale) * Screen.devicePixelRatio * appSettings.uiScale)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    // Compact title/artist beside the small artwork (portrait iOS only)
    MarqueeLabel {
        id: compactTitleMarquee
        badgeSize: root.explicit ? Math.round(root.iosCompactTitleSize * 0.8) : 0
        visible: root.isIos && opacity > 0.001
        opacity: root.iosCompactMetaAlpha
        x: root.iosCompactTitleX - inset
        y: root.iosCompactTitleY + root.iosCompactMetaDY
        width: Math.max(100, root.iosInset + root.iosContentW - 39 - root.starRoom - inset - root.iosCompactTitleX) + 2 * inset
        inset: root.iosCompactFade
        syncGroup: [compactArtistMarquee]
        height: Math.ceil(root.iosCompactTitleSize * 1.35)
        text: root.shownTitle
        changeKey: root.nowPlaying.title + "\n" + root.nowPlaying.artist
        changeAtOnce: root.isIos || root.isPhoneLandscape
        fontFamily: root.theme.fontFamily
        pixelSize: root.iosCompactTitleSize
        weight: Font.DemiBold
        color: "#ffffff"
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    MarqueeLabel {
        id: compactArtistMarquee
        visible: root.isIos && opacity > 0.001
        opacity: root.iosCompactMetaAlpha
        x: root.iosCompactTitleX - inset
        y: root.iosCompactArtistY + root.iosCompactMetaDY
        width: Math.max(100, root.iosInset + root.iosContentW - 39 - root.starRoom - inset - root.iosCompactTitleX) + 2 * inset
        inset: root.iosCompactFade
        syncGroup: [compactTitleMarquee]
        height: Math.ceil(root.iosCompactArtistSize * 1.35)
        text: root.shownArtist
        changeKey: root.nowPlaying.title + "\n" + root.nowPlaying.artist
        changeAtOnce: root.isIos || root.isPhoneLandscape
        changeDelay: 70
        fontFamily: root.theme.fontFamily
        pixelSize: root.iosCompactArtistSize
        weight: Font.Normal
        color: "#77ffffff"
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    // The bar at the top of Apple's player. Only for looks: there is nothing to pull down here.
    Rectangle {
        objectName: "topBar"
        // In a short window the cover reaches up to it.
        visible: root.isIos && root.iosExpandedArtTop > y + height + 8
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(root.height * 0.0797 - height / 2)
        width: Math.round(root.iosCluster * 0.1527)
        height: 4
        radius: 2
        color: "#48ffffff"
        antialiasing: true
        z: 6
        layer.enabled: visible
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
            Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    // tvOS centered metadata block with animated 4-bar equalizer indicator
    Column {
        id: tvMetaCol
        visible: root.isTvos
        x: root.tvArtLeft + root.albumSlideX
        // Under the cover. Immersive artwork takes that spot, so there it rests on the progress bar.
        readonly property real cardY: root.tvArtTop + root.tvArtSize + root.tvTitleGap
        y: cardY + (root.progressTopY - root.height * 0.03 - height - cardY) * root.bleedProgress
        width: root.tvArtSize
        spacing: Math.max(2, root.height * 0.0015)
        z: 6
        layer.enabled: root.isTvos
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
            Math.max(1, Math.ceil(Math.max(1, height) * Screen.devicePixelRatio * appSettings.uiScale)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }

        Row {
            id: tvTitleRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: root.tvTitleSize * 0.3

            PlayingBars {
                id: eqBars
                readonly property bool hasTrack: root.nowPlaying.title.length > 0
                    && root.nowPlaying.title !== "No song playing"
                    && root.nowPlaying.title !== "Enable Notification Access"
                visible: hasTrack
                playing: root.isTvos && hasTrack && root.nowPlaying.playing
                count: 4
                fromBottom: true
                rest: 0.16
                falloff: 0
                spacing: Math.max(1.5, root.tvTitleSize * 0.13)
                barWidth: Math.max(2, (root.tvTitleSize - 3 * spacing) / 4)
                radius: Math.max(1, root.tvTitleSize * 0.08)
                color: Qt.rgba(1, 1, 1, 0.6)
                height: root.tvTitleSize * 0.7
                anchors.verticalCenter: tvTitleText.verticalCenter
            }

            FadedText {
                id: tvTitleText
                width: Math.min(implicitWidth, Math.max(60, root.tvArtSize - eqBars.width - root.tvTitleSize * 0.4))
                text: root.shownTitle
                color: Qt.rgba(1, 1, 1, 0.68)
                font.family: root.theme.fontFamily
                font.pixelSize: root.tvTitleSize
                font.weight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }

        FadedText {
            width: Math.min(implicitWidth, parent.width)
            x: Math.max(0, Math.min(parent.width - width,
                tvTitleRow.x + tvTitleText.x + (tvTitleText.width - width) * 0.5))
            visible: text.length > 0
            text: root.shownArtist
            color: Qt.rgba(1, 1, 1, 0.52)
            font.family: root.theme.fontFamily
            font.pixelSize: root.tvArtistSize
            font.weight: Font.Normal
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }

    MetadataMenu {
        id: metadataMenu
        x: {
            if (root.isIos) return root.iosInset + root.iosContentW - width + 5.5
            if (root.isPhoneLandscape) return root.phoneRightX + root.phoneRightW - 15 * root.phoneUnit - width / 2
            if (root.isIpados) return root.ipadColLeft + root.ipadArtSize - width + root.columnSlideX
            if (root.isOldMac) return progressBar.x + 6.5 - width / 2 // the dots line up with the bar
            if (root.isTvos) return progressBar.x + progressBar.width - width
            return root.artworkRight - width + root.columnSlideX
        }
        y: {
            if (root.isIos) {
                // Rides with whichever metadata block is showing
                const big = root.iosExpandedTitleY + root.iosExpandedMetaDY + root.iosExpandedBlockH / 2 + 1 - height / 2
                const small = root.iosCompactArtTop + root.iosCompactArtSize / 2 - height / 2 + root.iosCompactMetaDY
                return big + (small - big) * root.iosSmallMix
            }
            if (root.isPhoneLandscape) return root.phoneHeaderMid - height / 2
            if (root.isIpados) return root.titleY + (root.titleSize * 1.24 + root.artistSize) / 2 - height / 2
            if (root.isTvos) return root.progressTopY - root.height * 0.0295 - height
            if (root.isOldMac) return root.oldRowMid + 0.75 - height / 2
            return (root.titleY + root.artistY + root.artistSize * 1.24) / 2 - height / 2
        }
        opacity: root.isTvos || root.isOldMac ? root.phoneControlsAlpha
            : (root.isIos ? Math.max(root.iosCompactMetaAlpha, root.iosExpandedMetaAlpha) : root.immersiveAlpha)
        visible: opacity > 0.001
        enabled: !(root.isTvos && root.tvosControlsIdle) && !root.immersiveIdle && !root.oldMacIdle
        buttonSize: root.metadataSize
        // On tvOS the dots are as wide as Apple's 28 pt symbol.
        iconSource: root.isIos || root.isPhoneLandscape ? "qrc:/icons/phone-dots.svg" : "qrc:/shared/icons/dots.svg"
        iconSize: root.isIos ? 24 : (root.isPhoneLandscape ? 24 * root.phoneUnit
            : (root.isIpados ? 14 : (root.isTvos ? root.metadataSize * 0.5 : -1)))
        transparentBackground: root.isIos || root.isPhoneLandscape || root.isOldMac
        extraItems: root.menuExtras
        menuPlacement: root.isOldMac ? "top-start" : root.isTvos ? "top-end" : "bottom-end"
        glassButton: root.isTvos
        classic: root.isOldMac
        focused: root.menuFocused
        backdropSource: root.backdropSource
        nowPlaying: root.nowPlaying
        appWindow: root.appWindow
        theme: root.theme
        menuView: root.menuView
        onOpenSettings: root.openSettings()
        onOpenLyrics: root.openLyrics()
        onOpenSources: root.openSources()
        onOpenAmbient: root.openAmbient()
        z: 16
    }

    FavoriteButton {
        id: favoriteButton
        objectName: "favoriteButton"
        x: metadataMenu.x - root.starRoom
        y: metadataMenu.y
        opacity: metadataMenu.opacity
        visible: root.starShows && available && opacity > 0.001
        enabled: metadataMenu.enabled
        buttonSize: metadataMenu.buttonSize
        iconSize: root.isIos || root.isPhoneLandscape ? metadataMenu.iconSize
            : root.isIpados ? 18 : metadataMenu.buttonSize * 0.75
        plain: metadataMenu.hideBackground
        nowPlaying: root.nowPlaying
        onListRequested: root.openFavorites()
        z: 16
    }

    ProgressBar {
        id: progressBar
        transform: Translate { y: root.iosDrop }
        x: {
            if (root.isIos) return root.iosInset
            if (root.isPhoneLandscape) return root.phoneRightX
            if (root.isIpados) return root.ipadColLeft + root.columnSlideX
            if (root.isTvos) return root.width * 0.042
            if (root.isOldMac) return root.oldBarX
            return root.artworkLeft + root.columnSlideX
        }
        y: root.progressTopY - (height - visualHeight) / 2
        width: {
            if (root.isIos) return root.iosContentW
            if (root.isPhoneLandscape) return root.phoneRightW
            if (root.isIpados) return root.ipadArtSize
            if (root.isTvos) return root.width * 0.916
            if (root.isOldMac) return root.oldBarW
            return root.artworkSize
        }
        opacity: root.barAlpha * (root.nowPlaying.duration > 0 ? 1.0 : 0.32)
        visible: opacity > 0.001
        enabled: (root.isOldMac || !root.controlsHidden) && root.nowPlaying.duration > 0
        visualHeight: root.progressHeight
        classic: root.isOldMac
        knobAlpha: root.phoneControlsAlpha
        wide: root.isIpados
        elastic: root.isIos || root.isPhoneLandscape
        ticked: root.isTvos
        focused: root.progressFocused
        theme: root.theme
        progress: root.nowPlaying.duration > 0
                  ? root.nowPlaying.position / root.nowPlaying.duration : 0
        onSeekRequested: function (fraction) {
            root.nowPlaying.seek(fraction * root.nowPlaying.duration)
        }
        onDraggingChanged: {
            elapsedClock.animate = dragging
            remainingClock.animate = dragging
        }
        z: 17
    }

    readonly property real displayedPosition: progressBar.dragging
        ? progressBar.dragFraction * root.nowPlaying.duration
        : root.nowPlaying.position

    readonly property real timeY: {
        if (isIos) return progressTopY + 18.5
        if (isPhoneLandscape) return phoneArtTop + phoneArtSize * 0.411 - timeSize * 0.62
        if (isIpados) return progressTopY + Math.max(12, ipadArtSize * 0.026)
        if (isTvos) return height * 0.8815 - timeSize * 0.8554
        if (isOldMac) return progressTopY - 11.5 - timeSize * 1.2 // above the bar
        return Math.max(progressTopY + progressHeight + 6, timeBaseline - timeSize * 0.8554)
    }

    readonly property string minus: phoneText ? "\u2013" : "-"

    NumericTextItem {
        id: elapsedClock
        x: root.isTvos
            ? root.theme.clamp(
                progressBar.x,
                progressBar.x + progressBar.width * progressBar.progress - contentWidth / 2,
                progressBar.x + progressBar.width - contentWidth - 60)
            : progressBar.x - (root.isOldMac ? 1.5 : 0)
        y: root.timeY - verticalPad
        width: Math.max(108, Math.ceil(root.timeSize * 7.5))
        height: implicitHeight
        opacity: root.barAlpha
        visible: opacity > 0.001
        transform: Translate {
            x: progressBar.leadingLabelShift
            y: root.iosDrop
        }
        text: root.theme.formatTime(root.displayedPosition)
        animate: false
        countsDown: false
        trailingAnchor: false
        color: progressBar.elasticActive ? "#ffffff" : root.isOldMac ? "#8cffffff" : (progressBar.elastic ? "#41ffffff" : "#3effffff")
        Behavior on color { ColorAnimation { duration: 220 } }
        fontFamily: root.theme.fontFamily
        fontSize: root.timeSize
        fontWeight: root.phoneText ? Font.Medium : root.isOldMac ? Font.Medium : Font.Normal
        letterSpacing: root.phoneText ? root.timeSize * 0.055 : 0
        plusLighter: !root.isOldMac
        stiffness: 210
        damping: 20.8
        staggerMs: 10
        dpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * appSettings.uiScale
    }

    // "Sing" or "Vocals" between the two times while Sing mode is on. AutoMix takes the
    // spot while it blends two songs.
    SweepLabel {
        readonly property string mix: singMode.mixState
        shown: mix !== "" || (singMode.enabled && !root.isTvos)
        opacity: root.barAlpha * fade
        property real fade: shown ? 1.0 : 0.0
        Behavior on fade { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
        text: mix === "mixing" ? "Mixing" : singMode.vocalsOnly ? "Vocals" : "Sing"
        fontFamily: root.theme.fontFamily
        fontSize: root.timeSize
        base: Math.max(0.36, elapsedClock.color.a)
        x: progressBar.x + (progressBar.width - width) / 2
        y: root.timeY + root.iosDrop
    }

    NumericTextItem {
        id: remainingClock
        x: progressBar.x + progressBar.width - width + (root.isOldMac ? 1 : 0)
        y: root.timeY - verticalPad
        width: Math.max(108, Math.ceil(root.timeSize * 7.5))
        height: implicitHeight
        opacity: root.barAlpha
        visible: opacity > 0.001
        transform: Translate {
            x: progressBar.trailingLabelShift
            y: root.iosDrop
        }
        text: root.minus + root.theme.formatTime(Math.max(0, root.nowPlaying.duration - root.displayedPosition))
        animate: false
        countsDown: false
        trailingAnchor: true
        color: progressBar.elasticActive ? "#ffffff" : root.isOldMac ? "#8cffffff" : (progressBar.elastic ? "#41ffffff" : "#3effffff")
        Behavior on color { ColorAnimation { duration: 220 } }
        fontFamily: root.theme.fontFamily
        fontSize: root.timeSize
        fontWeight: root.phoneText ? Font.Medium : root.isOldMac ? Font.Medium : Font.Normal
        letterSpacing: root.phoneText ? root.timeSize * 0.055 : 0
        plusLighter: !root.isOldMac
        stiffness: 210
        damping: 20.8
        staggerMs: 10
        dpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * appSettings.uiScale
    }

    Connections {
        target: root.nowPlaying
        function onTrackChanged() {
            elapsedClock.snapText(root.theme.formatTime(root.displayedPosition), root.displayedPosition)
            const rem = Math.max(0, root.nowPlaying.duration - root.displayedPosition)
            remainingClock.snapText(root.minus + root.theme.formatTime(rem), -rem)
        }
    }

    TransportControls {
        id: transportControls
        transform: Translate { y: root.iosButtonsDrop }
        opacity: root.phoneControlsAlpha
        visible: !root.isTvos && opacity > 0.001
        enabled: !root.controlsHidden
        uiStyle: root.uiStyle
        x: {
            if (root.isIos) return (root.width - root.iosCluster * 0.816) / 2
            if (root.isPhoneLandscape) return root.phoneRightX + (root.phoneRightW - width) / 2
            if (root.isIpados) return root.ipadColLeft + root.columnSlideX
            if (root.isOldMac) return root.oldBarX
            return root.artworkLeft + root.columnSlideX
        }
        y: {
            // Without the volume bar they sit halfway between the times and the row below.
            if (root.isIos) return root.height * (appSettings.volumeShown ? 0.7625 : 0.806) - height / 2
            if (root.isPhoneLandscape) return root.phoneArtTop + root.phoneArtSize * (appSettings.volumeShown ? 0.536 : 0.615) - height / 2
            if (root.isIpados) return Math.max(root.ipadArtBottom + root.ipadArtSize * 0.340 - height / 2, root.timeY + root.timeSize + 8)
            if (root.isOldMac) return root.oldRowMid - height / 2
            return Math.max(root.timeY + root.timeSize * 1.2 + 6, root.height * (root.theme.timeBaselineRatio + 0.005))
        }
        width: {
            if (root.isIos) return root.iosCluster * 0.816
            if (root.isPhoneLandscape) return 294 * root.phoneUnit // 98 pt between the buttons
            if (root.isIpados) return root.ipadArtSize
            if (root.isOldMac) return root.oldBarW
            return root.artworkSize
        }
        windowWidth: root.width
        windowHeight: root.height
        artworkSize: root.phoneArtSize
        phoneUnit: root.phoneUnit
        lyricsVisible: root.lyricsVisible
        lyricsAvailable: root.lyricsAvailable
        onToggleLyrics: root.toggleLyrics()
        nowPlaying: root.nowPlaying
        theme: root.theme
    }

    InlineVolumeBar {
        id: inlineVolumeBar
        transform: Translate { y: root.iosVolumeDrop }
        opacity: root.phoneControlsAlpha
        visible: appSettings.volumeShown && (root.isIos || root.isPhoneLandscape || root.isIpados) && opacity > 0.001
        enabled: !root.controlsHidden
        x: {
            if (root.isPhoneLandscape) return root.phoneRightX
            if (root.isIpados) return root.ipadColLeft + root.columnSlideX
            return root.iosInset
        }
        y: {
            if (root.isPhoneLandscape) return root.phoneArtTop + root.phoneArtSize * 0.721 - height / 2
            if (root.isIpados) return Math.max(root.ipadArtBottom + root.ipadArtSize * 0.447 - 20, transportControls.y + transportControls.height + 2)
            return root.height * 0.862 - 20
        }
        width: {
            if (root.isPhoneLandscape) return root.phoneRightW
            if (root.isIpados) return root.ipadArtSize
            return root.iosContentW
        }
        visualHeight: root.progressHeight
        iconSize: root.isPhoneLandscape ? Math.max(28, 31 * root.phoneUnit) : root.isIos ? 31 : 36
        wide: root.isIpados
        elastic: root.isIos || root.isPhoneLandscape
        value: root.nowPlaying.volume
        theme: root.theme
        onVolumeChanged: function (fraction) { root.nowPlaying.setVolume(fraction) }
        z: 17
    }
}
