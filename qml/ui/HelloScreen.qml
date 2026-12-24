pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "../solarium"

// First-launch Hello onboarding (port of src/renderer/ui/hello-screen.js and
// hello-screen.css on the legacy Electron app).
//
// The live backdrop fades in from black while the app icon, rendered as
// Liquid Glass, melts into a droplet that writes "hello" as the camera pulls
// back. It then keeps rewriting itself into
// other greetings, the old word un-writing as the next one is written, with
// the button's label following along. "Get Started" opens the setup flow
// (HelloSetup.qml); finishing it zooms the whole overlay away while the
// player is revealed underneath.
Item {
    id: root

    property Item backdropSource: null
    property var theme: null
    // Set on desktop: the hidden window chrome's drag strip stays usable.
    property var appWindow: null
    property var fontResolver: null
    property var player: null
    property string initialUiStyle: "macos"
    property string initialTheme: "dark"
    property bool initialLiquidGlass: true

    // Emitted with the settings chosen in HelloSetup when setup finishes.
    signal setupFinished(var settings)
    // The overlay starts leaving: reveal the player now.
    signal dismissStarted()
    // The exit animation is over: the overlay can be destroyed.
    signal finished()

    // Timeline (seconds), from hello-screen.js
    readonly property real startScale: 2.05
    readonly property real backdropFadeDelay: 0.5
    readonly property real backdropFadeDur: 1.20
    readonly property real morphStart: 2.00
    readonly property real morphDur: 0.85
    readonly property real morphEnd: morphStart + morphDur
    readonly property real scribbleStart: 2.88
    readonly property real scribbleDur: 3.55
    readonly property real camStart: 3.12
    readonly property real camDur: 2.60
    readonly property real bounceSettle: 1.20
    readonly property real buttonRevealAt: scribbleStart + scribbleDur

    // Greeting cycle; rows of image://hello/curve are in this order.
    readonly property var greetingLabels: ["Get Started", "はじめる", "Empezar", "시작하기", "Commencer",
                                           "开始", "Inizia", "Начать", "Бастау", "Başla", "Começar",
                                           "Los geht's"]
    readonly property real cycleStart: buttonRevealAt + 2.2
    readonly property real cyclePeriod: 5.4
    readonly property real eraseDur: 1.25
    readonly property real writeDelay: 0.3
    readonly property real writeDur: 2.6
    property int greetingIndex: 0
    // How long fresh ink keeps pulsing after it is drawn (hello_glass.frag).
    readonly property real inkSettle: 1.0
    // Between rewrites nothing moves, so the frame loop sleeps.
    property bool holding: false

    // The key light comes from the pointer (springy, in px); pointerWeight
    // fades between it and the default top-left light.
    property real pointerX: 0
    property real pointerY: 0
    property real pointerWeight: 0
    Behavior on pointerX { SpringAnimation { spring: 2.4; damping: 0.4; epsilon: 0.25 } }
    Behavior on pointerY { SpringAnimation { spring: 2.4; damping: 0.4; epsilon: 0.25 } }
    Behavior on pointerWeight { NumberAnimation { duration: 600; easing.type: Easing.InOutCubic } }
    // The frame loop is asleep during holds, so redraw for the light here.
    onPointerXChanged: if (holding) updateFrame()
    onPointerYChanged: if (holding) updateFrame()
    onPointerWeightChanged: if (holding) updateFrame()

    // "hello" artwork: viewBox and the path's first point, normalized.
    readonly property real helloVbW: 1230.94
    readonly property real helloVbH: 414.57
    readonly property real startPenNX: (-293.58 + 311.08) / helloVbW
    readonly property real startPenNY: (-104.62 + 476.02) / helloVbH

    property bool started: false
    property bool buttonVisible: false
    property bool settingUp: false
    property bool dismissing: false
    property real elapsed: 0
    property real backdropAlpha: 0
    property int warmupFrames: 0
    property real clockOrigin: 0
    property bool keyboardFocus: false

    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1.0
    readonly property bool assetsReady: iconSdfImage.status === Image.Ready
                                        && curveImage.status === Image.Ready

    focus: true

    function cubicBezier(x1, y1, x2, y2) {
        const cx = 3 * x1
        const bx = 3 * (x2 - x1) - cx
        const ax = 1 - cx - bx
        const cy = 3 * y1
        const by = 3 * (y2 - y1) - cy
        const ay = 1 - cy - by
        const sampleX = t => ((ax * t + bx) * t + cx) * t
        const sampleY = t => ((ay * t + by) * t + cy) * t
        const sampleDX = t => (3 * ax * t + 2 * bx) * t + cx
        return function (x) {
            if (x <= 0) return 0
            if (x >= 1) return 1
            let t = x
            for (let i = 0; i < 6; ++i) {
                const dx = sampleDX(t)
                if (Math.abs(dx) < 1e-6) break
                t = Math.min(1, Math.max(0, t - (sampleX(t) - x) / dx))
            }
            if (Math.abs(sampleX(t) - x) > 1e-4) {
                let lo = 0
                let hi = 1
                t = x
                for (let i = 0; i < 12; ++i) {
                    const sx = sampleX(t)
                    if (Math.abs(sx - x) < 1e-5) break
                    if (sx < x) lo = t
                    else hi = t
                    t = 0.5 * (lo + hi)
                }
            }
            return sampleY(t)
        }
    }

    readonly property var easeBackdropFade: cubicBezier(0.0, 0.0, 0.42, 1.0)
    readonly property var easeIntro: cubicBezier(0.16, 1.0, 0.30, 1.0)
    readonly property var easeIconMorph: cubicBezier(0.45, 0.0, 0.55, 1.0)
    readonly property var easeDotGrow: cubicBezier(0.22, 1.0, 0.36, 1.0)
    readonly property var easeScribble: cubicBezier(0.35, 0.04, 0.62, 1.0)
    readonly property var easeCameraPull: cubicBezier(0.28, 0.0, 0.42, 1.0)
    readonly property var easeErase: cubicBezier(0.5, 0.0, 0.7, 1.0)

    // Hello material face transform: tint [0.95, 0.985, 1, 0.22] folded with
    // the backdrop tone (saturation 1.16, brightness 1.06).
    function tintMatrix(tint, saturation, brightness) {
        const a = Math.max(0, Math.min(1, tint[3]))
        const luma = [0.2126, 0.7152, 0.0722]
        const rows = []
        for (let r = 0; r < 3; ++r) {
            const c = luma.map((w, col) => ((1 - saturation) * w + (r === col ? saturation : 0)) * brightness * (1 - a))
            rows.push(Qt.vector4d(c[0], c[1], c[2], tint[r] * a))
        }
        return rows
    }
    readonly property var faceMatrix: tintMatrix([0.95, 0.985, 1.0, 0.22], 1.16, 1.06)

    function start() {
        if (started || dismissing)
            return
        started = true
        warmupFrames = 0
        elapsed = 0
        updateFrame()
    }

    function clamp01(v) { return Math.min(1, Math.max(0, v)) }

    // Port of renderFrame() in hello-screen.js.
    function updateFrame() {
        const t = elapsed
        const viewW = Math.max(1, width)
        const viewH = Math.max(1, height)

        backdropAlpha = easeBackdropFade(clamp01((t - backdropFadeDelay) / backdropFadeDur))

        const iconSize = Math.min(260, Math.min(viewW, viewH) * 0.36)
        const centerX = viewW * 0.5
        const centerY = viewH * 0.5 - 12
        const helloW = Math.min(720, viewW * 0.78, viewH * 1.35)
        const helloH = helloW * (helloVbH / helloVbW)
        const helloX = centerX - helloW * 0.5
        const helloY = centerY - helloH * 0.5

        const baseStrokeRadius = (27.5 / helloVbW) * helloW
        const scribbleElapsed = t - scribbleStart
        const startPenX = helloX + startPenNX * helloW
        const startPenY = helloY + startPenNY * helloH

        let morphT = 0
        let iconScale = 1
        let iconDilate = 0
        let scribbleP = 0
        let showHello = 0
        let camScale = startScale
        let focusX = startPenX
        let focusY = startPenY

        if (t < morphStart) {
            iconScale = 0.94 + 0.06 * easeIntro(clamp01(t / 0.65))
        } else if (t < morphEnd) {
            const mt = (t - morphStart) / morphDur
            morphT = mt
            iconScale = 1.0 - 0.92 * easeIconMorph(mt)
            iconDilate = 5.5 * Math.sin(Math.PI * Math.min(1, mt * 1.15))
        } else {
            morphT = 1
            showHello = 1
            iconScale = 0.08
            scribbleP = easeScribble(clamp01(scribbleElapsed / scribbleDur))

            const cameraU = easeCameraPull(clamp01((t - camStart) / camDur))
            const zStart = 1 / startScale
            const z = zStart + (1.0 - zStart) * cameraU
            camScale = 1 / z
            focusX = startPenX - (startPenX - centerX) * cameraU * z
            focusY = startPenY - (startPenY - centerY) * cameraU * z

            if (t >= buttonRevealAt)
                revealGetStartedButton()
        }

        const settleElapsed = Math.max(0, t - 2.55)
        // One soft swell as the droplet lands, no ringing.
        const dropletPulse = 1.0 + 0.18 * settleElapsed * 9.0 * Math.exp(-settleElapsed * 9.0)
        const dotGrowRaw = clamp01(((t - morphStart) / morphDur - 0.14) / 0.72)
        const strokeRadius = baseStrokeRadius * dropletPulse
        const dotRadius = strokeRadius * startScale * easeDotGrow(dotGrowRaw)
        const strokeRadiusCss = strokeRadius * camScale

        const iconOpticalRadius = iconSize * 0.055
        const morphOpticalT = clamp01((t - morphStart) / morphDur)
        const r = Math.max(6, iconOpticalRadius
            + (strokeRadiusCss - iconOpticalRadius) * easeIconMorph(morphOpticalT))
        const lightSweep = Math.sin(Math.min(t, 7.2) * 0.85 - 0.8) * 0.22
        const baseAngle = -2.14 + lightSweep
        const toPointerX = pointerX - centerX
        const toPointerY = pointerY - centerY
        const pointerDist = Math.hypot(toPointerX, toPointerY)
        // Near the center the direction is unstable: blend back to the default.
        const follow = pointerDist > 1e-3 ? pointerWeight * clamp01(pointerDist / 140) : 0
        const keyAngle = follow > 0
            ? Math.atan2(Math.sin(baseAngle) * (1 - follow) + (toPointerY / pointerDist) * follow,
                         Math.cos(baseAngle) * (1 - follow) + (toPointerX / pointerDist) * follow)
            : baseAngle
        const keyDir = Qt.vector2d(Math.cos(keyAngle), Math.sin(keyAngle))
        const fillDir = Qt.vector2d(-keyDir.x, -keyDir.y)

        glass.iconRect = Qt.vector4d(centerX - iconSize * 0.5, centerY - iconSize * 0.5, iconSize, iconSize)
        glass.helloRect = Qt.vector4d(helloX, helloY, helloW, helloH)
        glass.scribbleP = scribbleP
        glass.scribbleElapsed = scribbleElapsed
        glass.strokeRadius = strokeRadius
        glass.dotCenter = Qt.vector2d(centerX, centerY)
        glass.dotRadius = dotRadius
        glass.morphT = morphT
        glass.iconScale = iconScale
        glass.iconDilate = iconDilate
        glass.showHello = showHello
        glass.camFocus = Qt.vector2d(focusX, focusY)
        glass.camCenter = Qt.vector2d(centerX, centerY)
        glass.camScale = camScale

        const count = greetingLabels.length
        if (t < cycleStart) {
            glass.wordA = 0
            glass.tailA = 0
            glass.showB = 0
            greetingIndex = 0
        } else {
            const since = t - cycleStart
            const k = Math.floor(since / cyclePeriod)
            const local = since - k * cyclePeriod
            const current = k % count
            const next = (k + 1) % count
            const writeT = local - writeDelay
            if (writeT < writeDur) {
                glass.wordA = current
                glass.tailA = local < eraseDur ? easeErase(local / eraseDur) : 1
                glass.wordB = next
                glass.headB = easeScribble(clamp01(writeT / writeDur))
                glass.elapsedB = writeT * (scribbleDur / writeDur)
                glass.showB = 1
                glass.scribbleElapsed = 1e4
            } else {
                glass.wordA = next
                glass.tailA = 0
                glass.showB = 0
                // Same clock B was drawn with, so its tip keeps settling.
                glass.scribbleElapsed = writeT * (scribbleDur / writeDur)
            }
            // Only "hello" is drawn without the shader, so its label stays.
            greetingIndex = stage.flatInk ? 0 : (writeT >= 0 ? next : current)
        }

        // Resolved Hello Liquid Glass material for optical radius r.
        glass.innerRefractionAmount = -(r * 1.95)
        glass.innerRefractionInvH = 1 / Math.max(r * 1.02, 5)
        glass.outerRefractionAmount = r * 0.72
        glass.outerRefractionInvH = 1 / Math.max(r * 0.55, 4)
        glass.refractionThresh0 = -Math.max(2.2, r * 0.16)
        glass.invAberrationHeight = 1 / r
        glass.kfDirection = fillDir
        glass.kfHeight = Math.max(2.4, r * 0.28)
        glass.shadowOffsetY = -Math.max(4, r * 0.30)
        glass.shadowInvRadius = 1 / Math.max(9, r * 0.65)
        glass.hlKeyDirection = keyDir
        glass.hlKeyHeight = Math.max(1.8, r * 0.19)
        glass.hlFillHeight = Math.max(1.5, r * 0.14)
        glass.hlDiffuseKeyHeight = Math.max(5.0, r * 0.66)
        glass.hlDiffuseFillHeight = Math.max(3.5, r * 0.40)
    }

    function revealGetStartedButton() {
        if (buttonVisible || dismissing)
            return
        buttonVisible = true
        getStarted.forceActiveFocus()
    }

    function beginSetup() {
        if (settingUp || dismissing || !buttonVisible)
            return
        settingUp = true
        setupLoader.active = true
    }

    function dismiss() {
        if (dismissing)
            return
        dismissing = true
        backdropAlpha = 1
        root.dismissStarted()
        exitAnimation.start()
    }

    onWidthChanged: if (started) updateFrame()
    onHeightChanged: if (started) updateFrame()
    onAssetsReadyChanged: if (assetsReady) start()
    Component.onCompleted: if (assetsReady) start()

    // Electron reveals "Get Started" at once if the icon can't be loaded.
    Connections {
        target: iconSdfImage
        function onStatusChanged() {
            if (iconSdfImage.status === Image.Error) {
                root.backdropAlpha = 1
                root.revealGetStartedButton()
            }
        }
    }

    // The first frame only builds the pipeline; the clock starts on the second
    // so shader compilation never eats into the backdrop's fade-in delay.
    // Returns when the timeline next moves if nothing moves at time t, else -1.
    function stillUntil(t) {
        if (t < scribbleStart + scribbleDur + inkSettle)
            return -1
        if (t < cycleStart)
            return cycleStart
        const k = Math.floor((t - cycleStart) / cyclePeriod)
        const local = t - cycleStart - k * cyclePeriod
        if (local < writeDelay + writeDur + inkSettle)
            return -1
        return cycleStart + (k + 1) * cyclePeriod
    }

    // Wall clock rather than the FrameAnimation's own, which restarts after
    // every hold.
    FrameAnimation {
        running: root.started && !root.settingUp && !root.dismissing && !root.holding
        onTriggered: {
            const now = Date.now() / 1000
            if (root.warmupFrames === 0) {
                root.warmupFrames = 1
            } else if (root.warmupFrames === 1) {
                root.warmupFrames = 2
                root.clockOrigin = now
            } else {
                root.elapsed = Math.max(0, now - root.clockOrigin)
            }
            root.updateFrame()
            if (root.warmupFrames < 2)
                return
            const resumeAt = root.stillUntil(root.elapsed)
            if (resumeAt > 0) {
                root.holding = true
                holdTimer.interval = Math.max(16, Math.round((resumeAt - root.elapsed) * 1000))
                holdTimer.restart()
            }
        }
    }

    Timer {
        id: holdTimer
        onTriggered: root.holding = false
    }

    Keys.onPressed: function (event) {
        root.keyboardFocus = true
        if (!root.settingUp && root.buttonVisible && !root.dismissing
            && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                || event.key === Qt.Key_Space || event.key === Qt.Key_Select)) {
            if (!event.isAutoRepeat)
                root.beginSetup()
        }
        // Nothing reaches the player while onboarding is up.
        event.accepted = true
    }
    Keys.onReleased: function (event) { event.accepted = true }

    // Swallow pointer input meant for the hidden player.
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onPressed: root.keyboardFocus = false
        onWheel: function (wheel) { wheel.accepted = true }
        onPositionChanged: function (mouse) {
            root.pointerX = mouse.x
            root.pointerY = mouse.y
            root.pointerWeight = 1
        }
        onExited: root.pointerWeight = 0
    }

    // Only the backdrop shows, but the top strip still drags the window.
    MouseArea {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.theme ? root.theme.titlebarHeight : 38
        z: 10
        visible: root.appWindow !== null && !root.dismissing
        acceptedButtons: Qt.LeftButton
        onPressed: function (mouse) { windowController.beginMove(root.appWindow, mapToGlobal(mouse.x, mouse.y)) }
        onPositionChanged: function (mouse) { if (pressed) windowController.updateDrag(mapToGlobal(mouse.x, mouse.y)) }
        onReleased: windowController.endDrag()
        onCanceled: windowController.endDrag()
    }

    // Holds the page black until the live backdrop fades in (the visible
    // backdrop and the refracted one use the same alpha).
    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: 1.0 - root.backdropAlpha
        visible: opacity > 0.0005
    }

    // Everything that zooms away on dismiss.
    Item {
        id: content
        anchors.fill: parent
        transformOrigin: Item.Center
        property real exitBlur: 0
        layer.enabled: root.dismissing
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: content.exitBlur
            autoPaddingEnabled: false
        }

        ParallelAnimation {
            id: exitAnimation
            NumberAnimation {
                target: content; property: "opacity"; to: 0; duration: 620
                easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
            }
            NumberAnimation {
                target: content; property: "scale"; to: 1.09; duration: 620
                easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
            }
            NumberAnimation {
                target: content; property: "exitBlur"; to: 1.0; duration: 620
                easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
            }
            onFinished: root.finished()
        }

        // The Hello glass canvas and the footer; fades away when setup opens.
        Item {
            id: stage
            anchors.fill: parent
            // OpenGL ES 2.0 can't run the glass lettering shader.
            readonly property bool flatInk: GraphicsInfo.api === GraphicsInfo.OpenGL
                && GraphicsInfo.majorVersion < 3
            transformOrigin: Item.Center
            property real setupBlur: root.settingUp ? 0.75 : 0
            opacity: root.settingUp ? 0 : 1
            scale: root.settingUp ? 1.06 : 1
            visible: opacity > 0.001
            layer.enabled: root.settingUp && visible
            layer.effect: MultiEffect {
                blurEnabled: true
                blurMax: 32
                blur: stage.setupBlur
                autoPaddingEnabled: false
            }
            Behavior on opacity { NumberAnimation { duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }
            Behavior on scale { NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }
            Behavior on setupBlur { NumberAnimation { duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.25, 0.1, 0.25, 1, 1, 1] } }

            ShaderEffectSource {
                id: backdropCapture
                visible: false
                sourceItem: root.backdropSource
                textureSize: Qt.size(Math.max(16, Math.ceil(root.width)), Math.max(16, Math.ceil(root.height)))
                mipmap: true
                smooth: true
                live: root.started && stage.visible
            }

            Image {
                id: iconSdfImage
                visible: false
                source: "image://hello/icon-sdf"
                asynchronous: true
                cache: false
                smooth: false
                mipmap: false
            }

            Image {
                id: curveImage
                visible: false
                source: "image://hello/curve"
                asynchronous: true
                cache: false
                smooth: false
                mipmap: false
            }

            HelloInk {
                visible: stage.flatInk && glass.showHello > 0.5
                x: glass.helloRect.x
                y: glass.helloRect.y
                width: glass.helloRect.z
                height: glass.helloRect.w
                strokeRadius: glass.strokeRadius
                writing: visible
            }

            ShaderEffect {
                id: glass
                anchors.fill: parent
                visible: !stage.flatInk && root.started && root.warmupFrames > 0 && root.backdropSource !== null
                blending: true
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/hello_glass.frag.qsb"

                property var sourceTex: backdropCapture
                property var iconSdfTex: iconSdfImage
                property var curveTex: curveImage

                property vector2d resolution: Qt.vector2d(root.width, root.height)
                property real contentsScale: root.dpr
                property vector2d sourceExtent: Qt.vector2d(backdropCapture.textureSize.width,
                                                            backdropCapture.textureSize.height)
                property real texelsPerPt: backdropCapture.textureSize.width / Math.max(1, root.width)
                property real lastMip: Math.floor(Math.log2(Math.max(backdropCapture.textureSize.width,
                                                                     backdropCapture.textureSize.height)))
                property real backdropAlpha: root.backdropAlpha

                property vector4d iconRect: Qt.vector4d(0, 0, 1, 1)
                property vector4d helloRect: Qt.vector4d(0, 0, 1, 1)
                property real scribbleP: 0
                property real scribbleElapsed: -1
                property real strokeRadius: 1
                property vector2d dotCenter: Qt.vector2d(0, 0)
                property real dotRadius: 0
                property real morphT: 0
                property real iconScale: 1
                property real iconDilate: 0
                property real showHello: 0
                property vector2d camFocus: Qt.vector2d(0, 0)
                property vector2d camCenter: Qt.vector2d(0, 0)
                property real camScale: 1
                property real wordA: 0
                property real tailA: 0
                property real wordB: 0
                property real headB: 0
                property real elapsedB: 0
                property real showB: 0

                property real innerRefractionAmount: 0
                property real innerRefractionInvH: 0.2
                property real outerRefractionAmount: 0
                property real outerRefractionInvH: 0.25
                property real refractionThresh0: -2.2
                property real refractionThresh1: 0
                property real refractionOpacity: 0.55
                property real blurRadius: 2.2 * texelsPerPt
                property real blurFillBlurRadius: 10.0 * texelsPerPt
                property real blurFillLightenOpacity: 0.24
                property real blurFillDarkenOpacity: 0
                property real blurFillNormalOpacity: 0.18
                property real aberrationAmount: 8.5 * 0.1
                property real invAberrationHeight: 0.1
                property vector4d faceCM0: root.faceMatrix[0]
                property vector4d faceCM1: root.faceMatrix[1]
                property vector4d faceCM2: root.faceMatrix[2]
                property vector2d kfDirection: Qt.vector2d(0, 1)
                property real kfHeight: 2.4
                property real kfSpread: 0.16
                property real kfAmount: 0.45
                property real kfEffectOffset: -0.4
                property real kfColorBias: -0.22
                property real shadowOffsetY: -4
                property real shadowInvRadius: 1 / 9
                property real shadowBlurRadius: 10.0 * texelsPerPt
                property real shadowOpacity: 0.048
                property real shadowContribution: 0.35
                property real shadowFaceOpacity: 0.35
                property vector4d shadowCM: Qt.vector4d(0.72, 0.74, 0.78, 0)

                property vector2d hlKeyDirection: Qt.vector2d(0, -1)
                property real hlKeyHeight: 1.8
                property real hlFillHeight: 1.5
                property real hlKeySpread: 0.22
                property real hlFillSpread: 0.36
                property real hlKeyAmount: 0.55
                property real hlFillAmount: 1.55
                property vector4d hlKeyColor: Qt.vector4d(1.0, 1.0, 1.0, 0.92)
                property vector4d hlFillColor: Qt.vector4d(0.90, 0.96, 1.0, 0.52)
                property real hlCurvature: 0.72
                property real hlDiffuseKeyHeight: 5.0
                property real hlDiffuseFillHeight: 3.5
                property real hlDiffuseKeySpread: -0.10
                property real hlDiffuseFillSpread: 0.18
                property real hlDiffuseKeyAmount: 2.2
                property real hlDiffuseFillAmount: 3.4
                property real hlEffectiveGain: 1.08
                property real hlGroupOpacity: 0.78
            }

            // "Get Started"
            Item {
                id: footer
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: Math.max(48, root.height * 0.08)
                width: getStarted.width
                height: getStarted.height
                opacity: root.buttonVisible ? 1 : 0
                visible: opacity > 0.001
                enabled: root.buttonVisible && !root.settingUp && !root.dismissing
                property real rise: root.buttonVisible ? 0 : 18
                property real grow: root.buttonVisible ? 1 : 0.92
                transform: [
                    Scale {
                        origin.x: footer.width * 0.5
                        origin.y: footer.height * 0.5
                        xScale: footer.grow
                        yScale: footer.grow
                    },
                    Translate { y: footer.rise }
                ]
                Behavior on opacity { NumberAnimation { duration: 620; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
                Behavior on rise { NumberAnimation { duration: 720; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
                Behavior on grow { NumberAnimation { duration: 720; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }

                Item {
                    id: getStarted
                    width: Math.max(168, label.implicitWidth + 60)
                    height: 46
                    activeFocusOnTab: true

                    transform: [
                        Scale {
                            origin.x: getStarted.width * 0.5
                            origin.y: getStarted.height * 0.5
                            xScale: buttonGlass.hostScaleX
                            yScale: buttonGlass.hostScaleY
                        },
                        Translate {
                            x: buttonGlass.hostTx
                            y: buttonGlass.hostTy
                        }
                    ]

                    LiquidGlassView {
                        id: buttonGlass
                        anchors.fill: parent
                        visible: root.buttonVisible
                        backdropSource: root.backdropSource
                        liveCapture: !root.settingUp
                        material: "regular"
                        dark: true
                        cornerRadius: 23
                        capturePad: 18
                        pressScaleAmount: 0.06
                    }

                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: root.greetingLabels[0]
                        color: "#ffffff"
                        font.family: root.theme ? root.theme.fontFamily : "SF Pro Display"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.24
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            shadowEnabled: true
                            shadowColor: "#38000000"
                            shadowVerticalOffset: 1
                            shadowHorizontalOffset: 0
                            shadowBlur: 0.12
                        }
                    }

                    // The label follows the greeting on screen.
                    SequentialAnimation {
                        id: labelSwap
                        NumberAnimation { target: label; property: "opacity"; to: 0; duration: 180; easing.type: Easing.InQuad }
                        ScriptAction { script: label.text = root.greetingLabels[root.greetingIndex] }
                        NumberAnimation { target: label; property: "opacity"; to: 1; duration: 320; easing.type: Easing.OutCubic }
                    }
                    Connections {
                        target: root
                        function onGreetingIndexChanged() { labelSwap.restart() }
                    }

                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -5
                        radius: height * 0.5
                        color: "transparent"
                        border.color: "#d9ffffff"
                        border.width: 2
                        antialiasing: true
                        visible: getStarted.activeFocus && root.keyboardFocus
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: function (ev) {
                            root.keyboardFocus = false
                            const g = mapToItem(root, ev.x, ev.y)
                            buttonGlass.beginPress(g.x, g.y, ev.x, ev.y)
                        }
                        onPositionChanged: function (ev) {
                            if (!pressed) return
                            const g = mapToItem(root, ev.x, ev.y)
                            buttonGlass.updatePress(g.x, g.y, ev.x, ev.y)
                        }
                        onReleased: buttonGlass.endPress()
                        onCanceled: buttonGlass.endPress()
                        onClicked: root.beginSetup()
                    }
                }
            }
        }

        Loader {
            id: setupLoader
            anchors.fill: parent
            active: false
            sourceComponent: HelloSetup {
                backdropSource: root.backdropSource
                theme: root.theme
                fontResolver: root.fontResolver
                player: root.player
                initialUiStyle: root.initialUiStyle
                initialTheme: root.initialTheme
                initialLiquidGlass: root.initialLiquidGlass
                onSetupDone: function (settings) {
                    root.setupFinished(settings)
                    // Let the chosen window size and controls settle first, so
                    // the player's reveal starts at its final layout.
                    settleTimer.start()
                }
            }
            onLoaded: item.forceActiveFocus()
        }

        Timer {
            id: settleTimer
            interval: 48
            onTriggered: root.dismiss()
        }
    }
}
