pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import YourLyrics 1.0
import "../solarium"
import "PlaybackMotion.js" as Motion
import "../solarium/SolariumSprings.js" as Springs

Item {
    id: root

    required property var nowPlaying
    required property var theme
    required property var appWindow
    required property var menuView
    property Item backdropSource: null
    property string uiStyle: "macos"
    property bool lyricsVisible: true
    property bool iosControlsIdle: false
    property bool tvosControlsIdle: false
    property bool menuFocused: false
    readonly property bool menuOpen: menuView ? menuView.isOpen : false
    property alias remoteMenuButton: metadataMenu
    property alias remoteProgressBar: progressBar
    function openPlayerMenu() { metadataMenu.openMenu() }
    function closeMenu() { if (menuView) menuView.close() }

    signal openSettings()
    signal openLyrics()
    signal toggleLyrics()

    readonly property bool isIos: uiStyle === "ios"
    readonly property bool isPhoneLandscape: uiStyle === "phone_landscape"
    readonly property bool isIpados: uiStyle === "ipados"
    readonly property bool isTvos: uiStyle === "tvos"
    readonly property bool isMacos: !isIos && !isPhoneLandscape && !isIpados && !isTvos
    readonly property bool iosCompact: isIos && lyricsVisible
    // One shared critically damped spring (0.32 s response, 1.0 damping) drives
    // artwork, extended animated artwork morph, title, artist, and menu together.
    property real iosCompactProgress: iosCompact ? 1.0 : 0.0
    property var _compactSpring: null
    onIosCompactChanged: {
        const target = iosCompact ? 1.0 : 0.0
        if (!isIos) {
            _compactSpring = null
            iosCompactProgress = target
            return
        }
        if (_compactSpring)
            Springs.retargetAnalyticalSpring(_compactSpring, target, 0.32, 1.0)
        else
            _compactSpring = Springs.makeAnalyticalSpring(iosCompactProgress, target, 0.32, 1.0)
        compactAnim.running = true
    }
    FrameAnimation {
        id: compactAnim
        onTriggered: {
            const s = root._compactSpring
            if (!s) { running = false; return }
            Springs.stepAnalyticalSpring(s, Math.min(frameTime, 0.05))
            if (Springs.isAnalyticalSettled(s, 0.0005, 0.002)) {
                root.iosCompactProgress = s.target
                root._compactSpring = null
                running = false
            } else {
                root.iosCompactProgress = s.value
            }
        }
    }

    readonly property real vh: height / 100

    // iOS metrics (full-width on widescreen with 460px phone cluster)
    readonly property real iosCluster: Math.min(width, 460)
    readonly property real iosInset: width * 0.085
    readonly property real iosContentW: width * 0.83
    readonly property real iosClusterLeft: Math.min((width - iosCluster) / 2, iosInset)
    readonly property real iosCompactArtSize: iosCluster * 0.174
    readonly property real iosExpandedArtSize: Math.min(width * 0.855, height * 0.46)
    readonly property real iosCompactArtLeft: Math.min(iosClusterLeft + iosCluster * 0.085, iosInset)
    readonly property real iosExpandedArtLeft: (width - iosExpandedArtSize) / 2
    readonly property real iosCompactArtTop: height * 0.08
    readonly property real iosExpandedArtTop: height * 0.311 - iosExpandedArtSize / 2
    readonly property real iosExpandedTitleSize: theme.clamp(18, width * 0.049, 21)
    readonly property real iosExpandedArtistSize: theme.clamp(17, width * 0.047, 20)
    readonly property real iosExpandedBlockH: iosExpandedTitleSize * 1.24 + 2 + iosExpandedArtistSize * 1.24
    readonly property real iosCompactTitleX: iosCompactArtLeft + iosCluster * 0.217
    readonly property real iosCompactTitleY: iosCompactArtTop + iosCompactArtSize / 2 - (16.5 * 1.24 + 2 + 15 * 1.24) / 2
    readonly property real iosCompactArtistY: iosCompactTitleY + 16.5 * 1.24 + 2
    readonly property real iosExpandedTitleY: Math.min(height * 0.565, height * 0.655 - iosExpandedBlockH - Math.max(14, height * 0.024))
    readonly property real iosExpandedArtistY: iosExpandedTitleY + iosExpandedTitleSize * 1.24 + 2

    // Phone landscape metrics — preserves 390px phone sizing while scaling
    // cleanly up to desktop / tablet landscape windows.
    readonly property real phoneArtSize: Math.min(height * 0.66, width * 0.37)
    readonly property real phoneArtLeft: Math.max(16, width * 0.085)
    readonly property real phoneArtTop: height * 0.50 - phoneArtSize / 2
    readonly property real phoneArtBottom: phoneArtTop + phoneArtSize
    readonly property real phoneRightX: phoneArtLeft + phoneArtSize + Math.max(28, width * 0.052)
    readonly property real phoneRightW: Math.max(180, width - phoneRightX - Math.max(16, width * 0.085))
    readonly property real phoneTitleSize: theme.clamp(17, height * 0.044, 34)
    readonly property real phoneArtistSize: Math.max(15, Math.round(phoneTitleSize * 0.88))
    readonly property real phoneHeaderTop: phoneArtTop + Math.max(4, phoneArtSize * 0.015)
    readonly property real phoneHeaderBottom: phoneHeaderTop + phoneTitleSize * 1.24 + 2 + phoneArtistSize * 1.24
    readonly property real phoneActionsY: Math.min(height - 28, phoneArtBottom - Math.max(10, phoneArtSize * 0.03))
    readonly property real phoneMidSpan: Math.max(80, phoneActionsY - phoneHeaderBottom)
    readonly property real phoneLyricsTop: phoneHeaderBottom + Math.max(4, height * 0.012)
    readonly property real phoneLyricsHeight: Math.max(120, phoneActionsY - Math.max(26, height * 0.045) - phoneLyricsTop)
    readonly property bool controlsHidden: (isPhoneLandscape && lyricsVisible) || (isIos && iosControlsIdle) || (isTvos && tvosControlsIdle)
    property real phoneControlsAlpha: controlsHidden ? 0.0 : 1.0
    Behavior on phoneControlsAlpha {
        enabled: root.isPhoneLandscape || root.isIos || root.isTvos
        NumberAnimation { duration: 300; easing.type: Easing.InOutQuad }
    }

    // iPadOS two-column landscape metrics (scales down cleanly on short phone landscape)
    readonly property real ipadTitleSize: Math.max(15, height * 0.0225)
    readonly property real ipadArtistSize: Math.max(14, height * 0.022)
    readonly property real ipadMetaGap: Math.max(10, height * 0.032)
    readonly property real ipadBottomStackH: Math.max(height * 0.33, ipadMetaGap + ipadTitleSize * 1.24 + ipadArtistSize * 1.28 + 112)
    readonly property real ipadArtSize: Math.min(height * 0.484, width * 0.34, Math.max(110, height - ipadBottomStackH - 36))
    readonly property real ipadColLeft: (width * 0.43 - ipadArtSize) / 2
    readonly property real ipadArtTop: Math.max(18, (height - (ipadArtSize + ipadBottomStackH)) / 2)
    readonly property real ipadArtBottom: ipadArtTop + ipadArtSize

    // tvOS layout metrics
    readonly property real tvArtSize: Math.min(width * 0.2725, height * 0.49)
    readonly property real tvArtLeft: width * 0.078
    readonly property real tvTitleSize: Math.max(14, height * 0.025)
    readonly property real tvArtistSize: Math.max(13, height * 0.025)
    readonly property real tvTitleGap: height * 0.016
    readonly property real tvGroupHeight: tvArtSize + tvTitleGap + (tvMetaCol.height > 0 ? tvMetaCol.height : (tvTitleSize * 1.35 + tvArtistSize * 1.35))
    readonly property real tvArtTop: Math.max(24, (height - tvGroupHeight) / 2)
    readonly property real tvControlSize: Math.max(32, height * 0.034)

    // Unified artwork geometry
    readonly property real artworkSize: {
        if (isIos) return iosExpandedArtSize + (iosCompactArtSize - iosExpandedArtSize) * iosCompactProgress
        if (isPhoneLandscape) return phoneArtSize
        if (isIpados) return ipadArtSize
        if (isTvos) return tvArtSize
        return Math.min(height * theme.artworkRatio, width * 0.42)
    }
    readonly property real artworkCenterX: width * theme.artworkCenterXRatio
    readonly property real artworkLeft: {
        if (isIos) return iosExpandedArtLeft + (iosCompactArtLeft - iosExpandedArtLeft) * iosCompactProgress
        if (isPhoneLandscape) return phoneArtLeft
        if (isIpados) return ipadColLeft
        if (isTvos) return tvArtLeft
        return artworkCenterX - artworkSize / 2
    }
    readonly property real artworkRight: artworkLeft + artworkSize
    readonly property real artworkTop: {
        if (isIos) return iosExpandedArtTop + (iosCompactArtTop - iosExpandedArtTop) * iosCompactProgress
        if (isPhoneLandscape) return phoneArtTop
        if (isIpados) return ipadArtTop
        if (isTvos) return tvArtTop
        return height * theme.artworkTopRatio
    }
    readonly property real artworkRadius: {
        if (isIos) return 10 + (5 - 10) * iosCompactProgress
        if (isPhoneLandscape) return Math.max(10, Math.round(phoneArtSize * 0.042))
        if (isIpados) return 10
        if (isTvos) return height * 0.01
        return height * theme.artifactRadiusRatio
    }

    readonly property real titleSize: {
        if (isIos) return 16.5
        if (isPhoneLandscape) return phoneTitleSize
        if (isIpados) return ipadTitleSize
        if (isTvos) return tvTitleSize
        return Math.max(15, height * theme.titleSizeRatio)
    }
    readonly property real artistSize: {
        if (isIos) return 15
        if (isPhoneLandscape) return phoneArtistSize
        if (isIpados) return ipadArtistSize
        if (isTvos) return tvArtistSize
        return Math.max(14, height * theme.artistSizeRatio)
    }
    // Portrait iOS keeps two metadata blocks instead of morphing one: the big
    // block rides under the artwork and fades out early, the small block rides
    // with the shrinking artwork into its spot beside it and fades in late.
    readonly property real iosTitleScale: isIos ? iosExpandedTitleSize / 16.5 : 1.0
    readonly property real iosArtistScale: isIos ? iosExpandedArtistSize / 15.0 : 1.0
    function _smooth(a, b, x) {
        const t = Math.max(0, Math.min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
    readonly property real iosExpandedMetaAlpha: isIos ? 1.0 - _smooth(0.08, 0.55, iosCompactProgress) : 1.0
    readonly property real iosCompactMetaAlpha: isIos ? _smooth(0.6, 0.93, iosCompactProgress) : 0.0
    // How much bigger the artwork is than its compact size right now
    readonly property real iosArtGrowth: artworkSize - iosCompactArtSize
    // Big block: fixed x, sits the same gap below the artwork's bottom edge
    readonly property real iosExpandedMetaY: artworkTop + artworkSize
        + (iosExpandedTitleY - iosExpandedArtTop - iosExpandedArtSize)
    // Small block: rests beside the artwork; while the artwork is bigger it is
    // pulled back over it (1.42x the growth leftwards, 0.77x downwards)
    readonly property real iosCompactMetaX: artworkLeft + artworkSize
        + (iosCompactTitleX - iosCompactArtLeft - iosCompactArtSize) - 1.42 * iosArtGrowth
    readonly property real iosCompactMetaDY: (artworkTop + artworkSize / 2)
        - (iosCompactArtTop + iosCompactArtSize / 2) + 0.77 * iosArtGrowth
    readonly property real timeSize: {
        if (isIos) return 12
        if (isPhoneLandscape) return theme.clamp(12, height * 0.022, 16)
        if (isIpados) return Math.max(11, height * 0.0155)
        if (isTvos) return Math.max(11, height * 0.021)
        return Math.max(10, height * theme.timeSizeRatio)
    }

    readonly property real titleBaseline: height * theme.titleBaselineRatio
    readonly property real artistBaseline: height * theme.artistBaselineRatio
    readonly property real timeBaseline: height * theme.timeBaselineRatio

    readonly property real progressTopY: {
        if (isIos) return height * 0.655
        if (isPhoneLandscape) return phoneHeaderBottom + phoneMidSpan * 0.19
        if (isIpados) return Math.max(ipadArtBottom + height * 0.123, artistY + artistSize * 1.28 + 10)
        if (isTvos) return height * 0.853
        return Math.max(artistY + artistSize * 1.35 + 10, height * theme.progressTopRatio)
    }
    readonly property real progressHeight: (isIos || isPhoneLandscape || isTvos)
        ? Math.max(4, height * 0.008)
        : Math.max(4, height * theme.progressHeightRatio)

    readonly property real metadataSize: {
        if (isIos) return 44
        if (isPhoneLandscape) return Math.max(36, Math.round(phoneTitleSize * 1.65))
        if (isIpados) return 28
        if (isTvos) return tvControlSize
        return Math.max(19, height * 0.025)
    }

    // Slide to center when lyrics are hidden (macOS, iPadOS, tvOS)
    property real slideProgress: lyricsVisible ? 0 : 1
    Behavior on slideProgress {
        NumberAnimation {
            duration: root.theme.toggleDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
    }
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
    readonly property real marqueeInset: 15
    readonly property real titleX: {
        if (isIos) return iosInset
        if (isPhoneLandscape) return phoneRightX
        if (isIpados) return ipadColLeft + columnSlideX
        if (isTvos) return tvArtLeft + albumSlideX
        return artworkLeft + columnSlideX
    }
    readonly property real titleW: {
        if (isIos) return Math.max(100, (iosInset + iosContentW - 44 - titleX) / Math.max(0.5, iosTitleScale))
        if (isPhoneLandscape) return Math.max(100, phoneRightW - 40)
        if (isIpados) return Math.max(100, ipadArtSize - 36)
        if (isTvos) return tvArtSize
        return Math.max(80, artworkSize - metadataSize - 8)
    }
    readonly property real titleY: {
        if (isIos) return iosExpandedMetaY
        if (isPhoneLandscape) return phoneHeaderTop
        if (isIpados) return ipadArtBottom + ipadMetaGap
        if (isTvos) return tvArtTop + tvArtSize + tvTitleGap
        return Math.max(artworkTop + artworkSize + 14, titleBaseline - titleSize * 0.8554)
    }
    readonly property real artistY: {
        if (isIos) return iosExpandedMetaY + (iosExpandedArtistY - iosExpandedTitleY)
        if (isPhoneLandscape) return phoneHeaderTop + phoneTitleSize * 1.24 + 1
        if (isIpados) return titleY + titleSize * 1.24 + 1
        if (isTvos) return titleY + titleSize * 1.3
        return Math.max(titleY + titleSize * 1.24, artistBaseline - artistSize * 0.8554)
    }

    readonly property bool bleedArtwork: appSettings.bleedArtwork && (isMacos || isIpados)
    property real bleedProgress: bleedArtwork ? 1 : 0
    Behavior on bleedProgress {
        NumberAnimation {
            duration: 650
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
    }

    // Animated artwork (square for macOS/iPadOS/tvOS/landscape iOS, tall extended for portrait iOS)
    // Keep the video fetched & loaded while toggling lyrics; only pause playback once compact.
    readonly property string desiredAnimatedAspect: (isIos && width <= height) ? "tall" : "square"
    readonly property bool wantAnimatedArt: hasMultimedia && appSettings.animatedCovers
    readonly property bool playAnimatedArt: wantAnimatedArt && (!iosCompact || iosCompactProgress < 0.995)
    readonly property bool animatedVideoReady: animArtLoader.item ? Boolean(animArtLoader.item.ready) : false
    readonly property real animatedFrameAspect: animArtLoader.item ? animArtLoader.item.frameAspect : 1
    readonly property bool supportsExtendedArt: isIos && (width > height || animatedFrameAspect < 0.99)
    readonly property bool extendedAnimatedArt: supportsExtendedArt && animatedVideoReady
    // Crossfades the extended animated artwork in when a track's video first becomes ready;
    // collapse/uncollapse itself is driven exclusively by iosCompactProgress (0.32 s spring).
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
            wantAnimatedArt)
    }

    onWantAnimatedArtChanged: syncAnimatedArt()
    onDesiredAnimatedAspectChanged: syncAnimatedArt()
    Component.onCompleted: syncAnimatedArt()

    Connections {
        target: root.nowPlaying
        function onTrackChanged() { root.syncAnimatedArt() }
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

    Item {
        id: artworkGroup
        objectName: "artworkGroup"
        readonly property real baseX: root.artworkLeft + root.albumSlideX
        readonly property real bleedX: 0
        readonly property real bleedW: root.isIpados
            ? root.width * (0.49 + 0.51 * root.slideProgress)
            : root.width * (0.54 + 0.46 * root.slideProgress)
        readonly property real bleedH: root.height * 0.78
        readonly property real stdX: baseX + (bleedX - baseX) * root.bleedProgress
        readonly property real stdY: root.artworkTop * (1.0 - root.bleedProgress)
        readonly property real stdW: root.artworkSize + (bleedW - root.artworkSize) * root.bleedProgress
        readonly property real stdH: root.artworkSize + (bleedH - root.artworkSize) * root.bleedProgress

        x: stdX
        y: stdY
        width: stdW
        height: stdH
        // When full-screen extended animated artwork is active on portrait iOS,
        // crossfade the square cover in linearly with t (0 -> 1) on top of the
        // shrinking extended canvas so it arrives cleanly as the compact thumbnail.
        opacity: (root.isIos && root.supportsExtendedArt)
            ? (1.0 - root.extendedReadyMix * (1.0 - Springs.clamp(root.iosCompactProgress, 0.0, 1.0)))
            : 1.0

        property real springVelocity: 0
        property bool moving: false
        property real playbackScale: 1
        readonly property real flatScaleMix: root.isTvos
            ? 1.0
            : Math.max(root.bleedProgress, root.extendedReadyMix, root.isIos ? root.iosCompactProgress : 0.0)
        scale: playbackScale + (1.0 - playbackScale) * flatScaleMix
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
        readonly property real shadowUnit: root.artworkRadius / 10 / Math.max(0.5, scale)
        readonly property real effectiveRadius: root.artworkRadius * (1.0 - root.bleedProgress)
        readonly property real surfaceAlphaMask: 1.0 - root.bleedProgress

        SoftShadow {
            anchors.fill: parent
            visible: artworkGroup.surfaceAlphaMask > 0.01 && !root.isTvos
            offsetY: (4 + 12 * artworkGroup.shadowProgress) * artworkGroup.shadowUnit
            radius: artworkGroup.effectiveRadius
            blur: (16 + 48 * artworkGroup.shadowProgress) * artworkGroup.shadowUnit
            spread: 0
            color: Qt.rgba(0, 0, 0, (0.15 + 0.3 * artworkGroup.shadowProgress) * artworkGroup.surfaceAlphaMask)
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
                property real bleedProgress: root.bleedProgress
                property real fadeX: root.bleedProgress * (1.0 - root.slideProgress)
            }

            Image {
                id: cover
                anchors.fill: parent
                property bool failed: false
                source: (!failed && root.nowPlaying.artwork.length) ? root.nowPlaying.artwork : "qrc:/shared/fallback.png"
                onStatusChanged: if (status === Image.Error && root.nowPlaying.artwork.length) failed = true
                fillMode: Image.PreserveAspectCrop
                smooth: true
                opacity: 1
            }

            Loader {
                id: animArtLoader
                parent: root.supportsExtendedArt ? extendedMorphContent : artworkSurface
                x: 0
                y: 0
                width: parent ? parent.width : 0
                height: parent ? parent.height : 0
                opacity: (!root.isIos || root.supportsExtendedArt)
                    ? 1.0
                    : Springs.clamp(2.0 - 2.0 * root.iosCompactProgress, 0.0, 1.0)
                active: root.wantAnimatedArt && animatedArtProvider && animatedArtProvider.videoUrl.length > 0
                source: "AnimatedArtworkLayer.qml"
                onLoaded: {
                    item.videoUrl = Qt.binding(function () { return animatedArtProvider.videoUrl })
                    item.active = Qt.binding(function () { return root.wantAnimatedArt })
                    item.playing = Qt.binding(function () { return root.playAnimatedArt })
                    item.extendedArtwork = Qt.binding(function () { return root.supportsExtendedArt })
                    item.extendedMix = Qt.binding(function () { return root.supportsExtendedArt ? 1.0 : 0.0 })
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.iosCompact || (root.isPhoneLandscape && root.lyricsVisible)
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: root.toggleLyrics()
        }

        Connections {
            target: root.nowPlaying
            function onTrackChanged() { cover.failed = false }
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
        opacity: root.iosExpandedMetaAlpha
        text: root.nowPlaying.title
        fontFamily: root.theme.fontFamily
        pixelSize: root.titleSize
        weight: Font.Medium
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
        opacity: root.iosExpandedMetaAlpha
        text: root.nowPlaying.artist
        fontFamily: root.theme.fontFamily
        pixelSize: root.artistSize
        weight: Font.Medium
        color: "#66ffffff"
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
        visible: root.isIos && opacity > 0.001
        opacity: root.iosCompactMetaAlpha
        x: root.iosCompactMetaX - inset
        y: root.iosCompactTitleY + root.iosCompactMetaDY
        width: Math.max(100, root.iosInset + root.iosContentW - 44 - root.iosCompactTitleX) + 2 * inset
        inset: root.marqueeInset
        syncGroup: [compactArtistMarquee]
        height: Math.ceil(16.5 * 1.35)
        text: root.nowPlaying.title
        fontFamily: root.theme.fontFamily
        pixelSize: 16.5
        weight: Font.Medium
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
        x: root.iosCompactMetaX - inset
        y: root.iosCompactArtistY + root.iosCompactMetaDY
        width: Math.max(100, root.iosInset + root.iosContentW - 44 - root.iosCompactTitleX) + 2 * inset
        inset: root.marqueeInset
        syncGroup: [compactTitleMarquee]
        height: Math.ceil(15 * 1.35)
        text: root.nowPlaying.artist
        fontFamily: root.theme.fontFamily
        pixelSize: 15
        weight: Font.Medium
        color: "#66ffffff"
        layer.enabled: true
        layer.smooth: true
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
        y: root.tvArtTop + root.tvArtSize + root.tvTitleGap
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

            Row {
                id: eqBars
                readonly property bool hasTrack: root.nowPlaying.title.length > 0
                    && root.nowPlaying.title !== "No song playing"
                    && root.nowPlaying.title !== "Enable Notification Access"
                visible: hasTrack
                readonly property real barW: Math.max(2, (root.tvTitleSize - 3 * spacing) / 4)
                property real pauseMix: root.nowPlaying.playing ? 1.0 : 0.0
                Behavior on pauseMix {
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }
                property real phase: 0.0
                FrameAnimation {
                    running: root.visible && root.isTvos && eqBars.hasTrack && (root.nowPlaying.playing || eqBars.pauseMix > 0.001)
                    onTriggered: eqBars.phase += Math.min(frameTime, 0.1)
                }
                spacing: Math.max(1.5, root.tvTitleSize * 0.13)
                height: root.tvTitleSize * 0.7
                anchors.verticalCenter: tvTitleText.verticalCenter

                Repeater {
                    model: [
                        { rest: 0.25, peak: 0.80, period: 0.85, offset: 0.20 },
                        { rest: 0.45, peak: 1.00, period: 0.65, offset: 0.50 },
                        { rest: 0.30, peak: 0.90, period: 0.95, offset: 0.70 },
                        { rest: 0.60, peak: 1.00, period: 0.75, offset: 0.30 }
                    ]
                    delegate: Item {
                        id: barItem
                        required property var modelData
                        width: eqBars.barW
                        height: eqBars.height
                        readonly property real wave: 0.5 - 0.5 * Math.cos(Math.PI * (eqBars.phase + modelData.offset) / modelData.period)
                        readonly property real activeLevel: modelData.rest + (modelData.peak - modelData.rest) * wave
                        Rectangle {
                            id: barRect
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: parent.height
                            radius: Math.max(1, root.tvTitleSize * 0.08)
                            color: Qt.rgba(1, 1, 1, 0.6)
                            transformOrigin: Item.Bottom
                            transform: Scale {
                                origin.y: barRect.height
                                yScale: 0.16 + (barItem.activeLevel - 0.16) * eqBars.pauseMix
                            }
                        }
                    }
                }
            }

            Text {
                id: tvTitleText
                width: Math.min(implicitWidth, Math.max(60, root.tvArtSize - eqBars.width - root.tvTitleSize * 0.4))
                text: root.nowPlaying.title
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

        Text {
            width: Math.min(implicitWidth, parent.width)
            x: Math.max(0, Math.min(parent.width - width,
                tvTitleRow.x + tvTitleText.x + (tvTitleText.width - width) * 0.5))
            visible: text.length > 0
            text: root.nowPlaying.artist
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
            if (root.isIos) return root.iosInset + root.iosContentW - width + 8
            if (root.isPhoneLandscape) return root.phoneRightX + root.phoneRightW - width + 6
            if (root.isIpados) return root.ipadColLeft + root.ipadArtSize - width + root.columnSlideX
            if (root.isTvos) return progressBar.x + progressBar.width - width
            return root.artworkRight - width + root.columnSlideX
        }
        y: {
            if (root.isIos) {
                // Rides with whichever metadata block is showing
                if (root.iosCompactProgress < 0.58)
                    return root.iosExpandedMetaY + root.iosExpandedBlockH / 2 - height / 2
                return root.iosCompactArtTop + root.iosCompactArtSize / 2 - height / 2 + root.iosCompactMetaDY
            }
            if (root.isPhoneLandscape) return (root.phoneHeaderTop + root.phoneHeaderBottom) / 2 - height / 2
            if (root.isIpados) return root.titleY + (root.titleSize * 1.24 + root.artistSize) / 2 - height / 2
            if (root.isTvos) return progressBar.y - Math.max(5, root.height * 0.008) - height
            return (root.titleY + root.artistY + root.artistSize * 1.24) / 2 - height / 2
        }
        opacity: root.isTvos ? root.phoneControlsAlpha
            : (root.isIos ? (root.iosCompactProgress < 0.58 ? root.iosExpandedMetaAlpha : root.iosCompactMetaAlpha) : 1.0)
        visible: opacity > 0.001
        enabled: !(root.isTvos && root.tvosControlsIdle)
        buttonSize: root.metadataSize
        iconSize: root.isIos ? 17 : (root.isPhoneLandscape ? Math.max(17, Math.round(root.phoneTitleSize * 0.82)) : (root.isIpados ? 14 : -1))
        transparentBackground: root.isIos || root.isPhoneLandscape
        menuPlacement: root.isTvos ? "top-end" : "bottom-end"
        glassButton: root.isTvos
        focused: root.menuFocused
        backdropSource: root.backdropSource
        nowPlaying: root.nowPlaying
        appWindow: root.appWindow
        theme: root.theme
        menuView: root.menuView
        onOpenSettings: root.openSettings()
        onOpenLyrics: root.openLyrics()
        z: 16
    }

    ProgressBar {
        id: progressBar
        x: {
            if (root.isIos) return root.iosInset
            if (root.isPhoneLandscape) return root.phoneRightX
            if (root.isIpados) return root.ipadColLeft + root.columnSlideX
            if (root.isTvos) return root.width * 0.042
            return root.artworkLeft + root.columnSlideX
        }
        y: root.progressTopY - (height - visualHeight) / 2
        width: {
            if (root.isIos) return root.iosContentW
            if (root.isPhoneLandscape) return root.phoneRightW
            if (root.isIpados) return root.ipadArtSize
            if (root.isTvos) return root.width * 0.916
            return root.artworkSize
        }
        opacity: root.phoneControlsAlpha * (root.nowPlaying.duration > 0 ? 1.0 : 0.32)
        visible: opacity > 0.001
        enabled: !root.controlsHidden && root.nowPlaying.duration > 0
        visualHeight: root.progressHeight
        brightFill: false
        wide: root.isIpados
        elastic: root.isIos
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
        if (isIos) return progressTopY + 16
        if (isPhoneLandscape) return progressTopY + 14
        if (isIpados) return progressTopY + 12
        if (isTvos) return height * 0.893 - timeSize * 0.8554
        return Math.max(progressTopY + progressHeight + 6, timeBaseline - timeSize * 0.8554)
    }

    NumericTextItem {
        id: elapsedClock
        x: root.isTvos
            ? root.theme.clamp(
                progressBar.x,
                progressBar.x + progressBar.width * progressBar.progress - contentWidth / 2,
                progressBar.x + progressBar.width - contentWidth - 60)
            : progressBar.x
        y: root.timeY - verticalPad
        width: Math.max(108, Math.ceil(root.timeSize * 7.5))
        height: implicitHeight
        opacity: root.phoneControlsAlpha
        visible: opacity > 0.001
        transform: Translate {
            x: progressBar.leadingLabelShift
        }
        text: root.theme.formatTime(root.displayedPosition)
        animate: false
        countsDown: false
        trailingAnchor: false
        color: progressBar.elasticActive ? "#ffffff" : (progressBar.elastic ? "#7affffff" : "#3effffff")
        Behavior on color { ColorAnimation { duration: 220 } }
        fontFamily: root.theme.fontFamily
        fontSize: root.timeSize
        fontWeight: Font.Normal
        plusLighter: true
        stiffness: 210
        damping: 20.8
        staggerMs: 10
        dpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * appSettings.uiScale
    }

    NumericTextItem {
        id: remainingClock
        x: progressBar.x + progressBar.width - width
        y: root.timeY - verticalPad
        width: Math.max(108, Math.ceil(root.timeSize * 7.5))
        height: implicitHeight
        opacity: root.phoneControlsAlpha
        visible: opacity > 0.001
        transform: Translate {
            x: progressBar.trailingLabelShift
        }
        text: "-" + root.theme.formatTime(Math.max(0, root.nowPlaying.duration - root.displayedPosition))
        animate: false
        countsDown: false
        trailingAnchor: true
        color: progressBar.elasticActive ? "#ffffff" : (progressBar.elastic ? "#7affffff" : "#3effffff")
        Behavior on color { ColorAnimation { duration: 220 } }
        fontFamily: root.theme.fontFamily
        fontSize: root.timeSize
        fontWeight: Font.Normal
        plusLighter: true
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
            remainingClock.snapText("-" + root.theme.formatTime(rem), -rem)
        }
    }

    TransportControls {
        id: transportControls
        opacity: root.phoneControlsAlpha
        visible: !root.isTvos && opacity > 0.001
        enabled: !root.controlsHidden
        uiStyle: root.uiStyle
        x: {
            if (root.isIos) return (root.width - root.iosCluster * 0.816) / 2
            if (root.isPhoneLandscape) return root.phoneRightX + (root.phoneRightW - root.phoneRightW * 0.84) / 2
            if (root.isIpados) return root.ipadColLeft + root.columnSlideX
            return root.artworkLeft + root.columnSlideX
        }
        y: {
            if (root.isIos) return root.height * 0.767 - height / 2
            if (root.isPhoneLandscape) return root.phoneHeaderBottom + root.phoneMidSpan * 0.50 - height / 2
            if (root.isIpados) return Math.max(root.ipadArtBottom + root.height * 0.221 - height / 2, root.timeY + root.timeSize + 8)
            return Math.max(root.timeY + root.timeSize * 1.2 + 6, root.height * (root.theme.timeBaselineRatio + 0.005))
        }
        width: {
            if (root.isIos) return root.iosCluster * 0.816
            if (root.isPhoneLandscape) return root.phoneRightW * 0.84
            if (root.isIpados) return root.ipadArtSize
            return root.artworkSize
        }
        windowWidth: root.width
        windowHeight: root.height
        nowPlaying: root.nowPlaying
        theme: root.theme
    }

    InlineVolumeBar {
        id: inlineVolumeBar
        opacity: root.phoneControlsAlpha
        visible: (root.isIos || root.isPhoneLandscape || root.isIpados) && opacity > 0.001
        enabled: !root.controlsHidden
        x: {
            if (root.isPhoneLandscape) return root.phoneRightX
            if (root.isIpados) return root.ipadColLeft + root.columnSlideX
            return root.iosInset
        }
        y: {
            if (root.isPhoneLandscape) return root.phoneHeaderBottom + root.phoneMidSpan * 0.80 - 20
            if (root.isIpados) return Math.max(root.ipadArtBottom + root.height * 0.31 - 20, transportControls.y + transportControls.height + 2)
            return root.height * 0.86 - 20
        }
        width: {
            if (root.isPhoneLandscape) return root.phoneRightW
            if (root.isIpados) return root.ipadArtSize
            return root.iosContentW
        }
        visualHeight: root.progressHeight
        wide: root.isIpados
        elastic: root.isIos
        value: root.nowPlaying.volume
        theme: root.theme
        onVolumeChanged: function (fraction) { root.nowPlaying.setVolume(fraction) }
        z: 17
    }
}
