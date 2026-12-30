pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property var nowPlaying
    required property var theme
    property bool lyricsVisible: true
    // Only one backdrop should advance the shared loudness pulse
    property bool drivesLoudness: true
    // What the colours swell with; a preview passes its own.
    property var pulse: loudnessTap
    // Keeps the lively look for every song, lyrics or not.
    property bool alwaysExciting: false
    readonly property bool exciting: alwaysExciting || (lyricsVisible && nowPlaying.lyrics.length > 0)
    property bool forcePortrait: false
    property string uiStyle: "macos"
    // tvOS has a backdrop of its own, and darkens it behind the controls.
    readonly property bool tv: uiStyle === "tvos"
    // So does the full-screen player of macOS 15.
    readonly property bool oldMac: uiStyle === "macos_old"
    readonly property bool ownScene: tv || oldMac
    property bool controlsShown: true
    readonly property bool landscape: !forcePortrait && width >= height
    property real time: 0
    property real pinch: (exciting || appSettings.backdropAlwaysWarp) ? 1 : 0
    // Apple's four values: calmer without lyrics, and stronger where the window is wide.
    property real saturation: landscape ? (exciting ? 2.4 : 2.9) : (exciting ? 2.0 : 2.4)
    // Developer options can pin one of the five meshes; otherwise a random one per launch.
    readonly property int randomMesh: Math.floor(Math.random() * 5)
    // The three meshes tvOS uses.
    readonly property int tvMesh: [1, 3, 4].indexOf(meshIndex) >= 0 ? meshIndex : [1, 3, 4][meshIndex % 3]
    property int meshIndex: appSettings.backdropMesh >= 0 ? appSettings.backdropMesh : randomMesh
    // Music on macOS 15 draws one of its five grids each time the player opens. Ours stays open,
    // so every song draws a new one.
    property int oldMacMesh: meshIndex
    property int oldMacPrevMesh: meshIndex
    property real oldMacMeshMix: 1
    onMeshIndexChanged: showOldMacMesh(meshIndex)
    function showOldMacMesh(index) {
        oldMacPrevMesh = oldMacMesh
        oldMacMesh = index
        if (oldMac)
            oldMacMeshFade.restart()
    }
    NumberAnimation { id: oldMacMeshFade; target: root; property: "oldMacMeshMix"; from: 0; to: 1; duration: 500 }
    // The song the grid was drawn for: trackChanged also comes for a new cover or length, and
    // from players that report the same song again on pause and play.
    property string meshSong: ""
    function songKey() {
        return nowPlaying.title ? nowPlaying.title + "\n" + (nowPlaying.artist ?? "") : ""
    }
    Connections {
        target: root.nowPlaying
        ignoreUnknownSignals: true
        function onTrackChanged() {
            const song = root.songKey()
            if (!song.length || song === root.meshSong)
                return
            const first = !root.meshSong.length
            root.meshSong = song
            if (first || !root.oldMac || appSettings.backdropMesh >= 0)
                return
            // Grids 2 and 3 are the same shape, in Apple's list as well.
            const others = [0, 1, 2, 3, 4].filter(i => i !== root.oldMacMesh && i + root.oldMacMesh !== 5)
            root.showOldMacMesh(others[Math.floor(Math.random() * others.length)])
        }
    }
    readonly property string meshPrefix: "qrc:/amlbg/" + (landscape ? "landscape-" : "portrait-") + meshIndex

    // Artwork crossfade state (ping-pong between artSlot0 and artSlot1 so
    // both samplers always hold valid GPU textures with zero decode hitch).
    readonly property string fallbackArtwork: "qrc:/shared/fallback.png"
    // Used instead of the fallback while nothing is playing (Hello screen).
    property string idleArtwork: ""
    // First frame of the track's animated cover; preferred over the static artwork.
    property string animatedFrame: ""
    readonly property string desiredArtwork: animatedFrame.length ? animatedFrame
        : nowPlaying.artwork.length ? nowPlaying.artwork
        : (idleArtwork.length ? idleArtwork : fallbackArtwork)
    property int activeSlot: 0
    property int prevSlot: 0
    property int pendingSlot: -1
    property string committedUrl: ""
    property string requestedUrl: ""
    property bool hasInitialArtwork: false
    property real crossfadeProgress: 1.0
    readonly property real crossfadeDuration: tv ? 2.0 : oldMac ? 0.5 : 1.35
    // Even speed: the shader eases each spot as the new colours reach it.
    readonly property real crossfadeMix: crossfadeProgress

    function slotItem(idx) {
        return idx === 0 ? artSlot0 : artSlot1
    }

    function commitSlot(slotIdx) {
        const img = slotItem(slotIdx)
        pendingSlot = -1
        committedUrl = String(img.source)
        if (!hasInitialArtwork) {
            prevSlot = slotIdx
            activeSlot = slotIdx
            crossfadeProgress = 1.0
            hasInitialArtwork = true
            console.log("[backdrop] initial artwork committed slot=" + slotIdx + " url=" + committedUrl)
            return
        }
        if (slotIdx === activeSlot) {
            crossfadeProgress = 1.0
            return
        }
        prevSlot = activeSlot
        activeSlot = slotIdx
        crossfadeProgress = 0.0
        settling = true
        settleTimer.restart()
        console.log("[backdrop] crossfade start prevSlot=" + prevSlot + " -> activeSlot=" + activeSlot + " url=" + committedUrl)
    }

    function requestArtwork(url) {
        // A new song without a cover yet: stay as we are. And let a running change
        // finish first, since starting another halfway would jump.
        if (hasInitialArtwork && (nowPlaying.artworkPending === true || crossfadeProgress < 1.0))
            return
        const nextUrl = url && url.length ? url : fallbackArtwork
        requestedUrl = nextUrl
        if (nextUrl === committedUrl && pendingSlot < 0)
            return
        const targetSlot = hasInitialArtwork ? (1 - activeSlot) : 0
        const img = slotItem(targetSlot)
        pendingSlot = targetSlot
        console.log("[backdrop] requestArtwork url=" + nextUrl + " targetSlot=" + targetSlot)
        if (String(img.source) === nextUrl && img.status === Image.Ready) {
            commitSlot(targetSlot)
            return
        }
        img.source = nextUrl
    }

    readonly property bool artworkPending: nowPlaying.artworkPending === true
    onDesiredArtworkChanged: requestArtwork(desiredArtwork)
    onArtworkPendingChanged: requestArtwork(desiredArtwork)

    Component.onCompleted: {
        meshSong = songKey()
        requestedUrl = desiredArtwork
        artSlot0.source = desiredArtwork
        artSlot1.source = desiredArtwork
        pendingSlot = 0
        if (artSlot0.status === Image.Ready)
            commitSlot(0)
    }

    Behavior on pinch {
        NumberAnimation { duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.42,0,0.58,1,1,1] }
    }
    Behavior on saturation { NumberAnimation { duration: 400 } }

    // The backdrop keeps moving while a song is paused, except in the macOS 15 player and on the
    // desktop wallpaper, which is always on screen: those rest once their transitions are done.
    property bool restWhenPaused: false
    readonly property bool moving: nowPlaying.playing || settling
        || (!restWhenPaused && !oldMac && !!nowPlaying.title)
    property bool settling: false
    onExcitingChanged: { settling = true; settleTimer.restart() }
    Timer { id: settleTimer; interval: 1800; onTriggered: root.settling = false }
    FrameAnimation {
        running: root.visible
            && (Qt.platform.os !== "android" || Qt.application.state === Qt.ApplicationActive)
            && (root.moving || root.crossfadeProgress < 1.0 || loudnessTap.active)
        onTriggered: {
            const dt = Math.min(frameTime, 0.1)
            if (root.moving)
                root.time += dt
            if (root.crossfadeProgress < 1.0) {
                root.crossfadeProgress = Math.min(1.0, root.crossfadeProgress + dt / root.crossfadeDuration)
                if (root.crossfadeProgress >= 1.0 && root.requestedUrl !== root.desiredArtwork)
                    root.requestArtwork(root.desiredArtwork)
            }
            if (root.drivesLoudness)
                loudnessTap.step(dt, root.exciting)
        }
    }

    Image {
        id: artSlot0
        visible: false
        asynchronous: true
        cache: true
        sourceSize: Qt.size(512, 512)
        onStatusChanged: {
            if (root.pendingSlot !== 0)
                return
            if (status === Image.Ready) {
                root.commitSlot(0)
            } else if (status === Image.Error && String(source) !== root.fallbackArtwork) {
                source = root.fallbackArtwork
            }
        }
    }

    Image {
        id: artSlot1
        visible: false
        asynchronous: true
        cache: true
        sourceSize: Qt.size(512, 512)
        onStatusChanged: {
            if (root.pendingSlot !== 1)
                return
            if (status === Image.Ready) {
                root.commitSlot(1)
            } else if (status === Image.Error && String(source) !== root.fallbackArtwork) {
                source = root.fallbackArtwork
            }
        }
    }

    Image { id: fromMesh; visible: false; source: root.meshPrefix + "-from.png"; smooth: false }
    Image { id: toMesh; visible: false; source: root.meshPrefix + "-to.png"; smooth: false }

    readonly property real renderScale: Qt.platform.os === "android" ? 0.35 : 0.5

    Loader {
        anchors.fill: parent
        active: root.tv
        sourceComponent: TvBackdrop {
            artwork: root.activeSlot === 0 ? artSlot0 : artSlot1
            prevArtwork: root.prevSlot === 0 ? artSlot0 : artSlot1
            crossfade: root.crossfadeMix
            time: root.time
            pulse: root.pulse
            controlsShown: root.controlsShown
            flat: screenPass.flat
            mesh: "qrc:/amlbg/landscape-" + root.tvMesh + "-to.png"
        }
    }

    Loader {
        anchors.fill: parent
        active: root.oldMac
        sourceComponent: OldMacBackdrop {
            artwork: root.activeSlot === 0 ? artSlot0 : artSlot1
            prevArtwork: root.prevSlot === 0 ? artSlot0 : artSlot1
            crossfade: root.crossfadeMix
            time: root.time
            pulse: root.pulse
            flat: screenPass.flat
            // Its five grids are the ones iPhones use in portrait.
            mesh: "qrc:/amlbg/portrait-" + root.oldMacMesh
            prevMesh: "qrc:/amlbg/portrait-" + root.oldMacPrevMesh
            meshMix: root.oldMacMeshMix
        }
    }

    ShaderEffect {
        id: rotating
        width: root.ownScene ? 1 : Math.max(1, Math.floor(root.width * Screen.devicePixelRatio * appSettings.uiScale * root.renderScale / 4))
        height: root.ownScene ? 1 : Math.max(1, Math.floor(root.height * Screen.devicePixelRatio * appSettings.uiScale * root.renderScale / 4))
        visible: false
        blending: false
        property var artwork: root.activeSlot === 0 ? artSlot0 : artSlot1
        property var prevArtwork: root.prevSlot === 0 ? artSlot0 : artSlot1
        property real time: root.time
        property real aspect: root.width / Math.max(1, root.height)
        property real spectrumScale: root.pulse.spectrumScale
        property real crossfade: root.crossfadeMix
        property real contrast: root.pulse.contrastBoost
        property real saturation: root.saturation + root.pulse.saturationBoost
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_rotate.frag.qsb"
        layer.enabled: true
        layer.format: GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.majorVersion < 3
            ? ShaderEffectSource.RGBA8 : ShaderEffectSource.RGBA16F
        layer.smooth: true
        layer.textureSize: Qt.size(width, height)
    }

    // Same sigma quantisation, radius and two separable passes as _drawBlur.
    property real blurRadius: landscape ? (exciting ? 120 : 200) : (exciting ? 85 : 160)
    Behavior on blurRadius { SmoothedAnimation { velocity: 60 } }
    readonly property real sigma: Math.max(0.5, Math.round(blurRadius * root.renderScale * Screen.devicePixelRatio * appSettings.uiScale / 4 * 2) / 2)

    ShaderEffect {
        id: blurHorizontal
        width: rotating.width; height: rotating.height
        visible: false
        blending: false
        property var sourceTexture: rotating
        property real sigma: root.sigma
        property int radius: Math.min(512, Math.max(1, Math.ceil(3 * sigma)))
        property vector2d direction: Qt.vector2d(1, 0)
        property vector2d texel: Qt.vector2d(1 / width, 1 / height)
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_blur.frag.qsb"
        layer.enabled: true
        layer.format: GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.majorVersion < 3
            ? ShaderEffectSource.RGBA8 : ShaderEffectSource.RGBA16F
        layer.smooth: true
        layer.textureSize: Qt.size(width, height)
    }

    ShaderEffect {
        id: blur
        width: rotating.width; height: rotating.height
        visible: false
        blending: false
        property var sourceTexture: blurHorizontal
        property real sigma: root.sigma
        property int radius: Math.min(512, Math.max(1, Math.ceil(3 * sigma)))
        property vector2d direction: Qt.vector2d(0, 1)
        property vector2d texel: Qt.vector2d(1 / width, 1 / height)
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/amlbg_blur.frag.qsb"
        layer.enabled: true
        layer.format: GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.majorVersion < 3
            ? ShaderEffectSource.RGBA8 : ShaderEffectSource.RGBA16F
        layer.smooth: true
        layer.textureSize: Qt.size(width, height)
    }

    ShaderEffect {
        id: screenPass
        visible: !root.ownScene
        anchors.fill: parent
        scale: 1.05
        blending: false
        property var blurred: blur
        property var meshFrom: fromMesh
        property var meshTo: toMesh
        property vector2d itemSize: Qt.vector2d(width, height)
        property real pinchMix: root.pinch
        property real warpMix: (Math.sin(root.time / 3.5) + 1) * 0.5
        property real contrast: root.pulse.contrastBoost
        property real saturation: root.saturation + root.pulse.saturationBoost
        mesh: GridMesh { resolution: root.landscape ? Qt.size(32, 32) : Qt.size(20, 20) }
        // OpenGL ES 2.0 can't run the warped mesh.
        // Developer options can force it to test the flat path on any device.
        readonly property bool flat: appSettings.backdropFlat
            || (GraphicsInfo.api === GraphicsInfo.OpenGL && GraphicsInfo.majorVersion < 3)
        vertexShader: flat ? "qrc:/shaders/default_300es.vert.qsb" : "qrc:/shaders/amlbg_pinch.vert.qsb"
        fragmentShader: flat ? "qrc:/shaders/amlbg_flat.frag.qsb" : "qrc:/shaders/amlbg_pinch.frag.qsb"
    }

    // iPhone and iPad: Apple Music's backdrop darkens over the bottom half, in a straight line
    // to 38% black (measured in an iOS 27 screenshot).
    Rectangle {
        anchors.fill: parent
        visible: root.uiStyle === "ios" || root.uiStyle === "ipados" || root.uiStyle === "phone_landscape"
        gradient: Gradient {
            GradientStop { position: 0.5; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.38) }
        }
    }
}
