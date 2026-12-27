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
    readonly property bool exciting: lyricsVisible && nowPlaying.lyrics.length > 0
    property bool forcePortrait: false
    property string uiStyle: "macos"
    // tvOS has a backdrop of its own, and darkens it behind the controls.
    readonly property bool tv: uiStyle === "tvos"
    property bool controlsShown: true
    readonly property bool landscape: !forcePortrait && width >= height
    property real time: 0
    property real pinch: (exciting || appSettings.backdropAlwaysWarp) ? 1 : 0
    property real saturation: 2.4
    // Developer options can pin one of the five meshes; otherwise a random one per launch.
    readonly property int randomMesh: Math.floor(Math.random() * 5)
    // The three meshes tvOS uses.
    readonly property int tvMesh: [1, 3, 4].indexOf(meshIndex) >= 0 ? meshIndex : [1, 3, 4][meshIndex % 3]
    property int meshIndex: appSettings.backdropMesh >= 0 ? appSettings.backdropMesh : randomMesh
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
    readonly property real crossfadeDuration: tv ? 2.0 : 1.35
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

    // Allow intensity and crossfade transitions to finish before freezing a paused backdrop.
    property bool settling: false
    onExcitingChanged: { settling = true; settleTimer.restart() }
    Timer { id: settleTimer; interval: 1800; onTriggered: root.settling = false }
    FrameAnimation {
        running: root.visible
            && (Qt.platform.os !== "android" || Qt.application.state === Qt.ApplicationActive)
            && (root.nowPlaying.playing || root.settling || root.crossfadeProgress < 1.0 || loudnessTap.active)
        onTriggered: {
            const dt = Math.min(frameTime, 0.1)
            if (root.nowPlaying.playing || root.settling)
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

    ShaderEffect {
        id: rotating
        width: root.tv ? 1 : Math.max(1, Math.floor(root.width * Screen.devicePixelRatio * appSettings.uiScale * root.renderScale / 4))
        height: root.tv ? 1 : Math.max(1, Math.floor(root.height * Screen.devicePixelRatio * appSettings.uiScale * root.renderScale / 4))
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
        visible: !root.tv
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

    // iOS and iPadOS: Apple Music's backdrop is the same colour at the top but gets steadily
    // darker toward the bottom (measured from a side-by-side screenshot: about 0.91 of our
    // brightness near the top down to 0.67 near the bottom).
    Rectangle {
        anchors.fill: parent
        visible: root.uiStyle === "ios" || root.uiStyle === "ipados"
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.07) }
            GradientStop { position: 0.2; color: Qt.rgba(0, 0, 0, 0.09) }
            GradientStop { position: 0.43; color: Qt.rgba(0, 0, 0, 0.125) }
            GradientStop { position: 0.64; color: Qt.rgba(0, 0, 0, 0.18) }
            GradientStop { position: 0.77; color: Qt.rgba(0, 0, 0, 0.255) }
            GradientStop { position: 0.89; color: Qt.rgba(0, 0, 0, 0.33) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.38) }
        }
    }
}
