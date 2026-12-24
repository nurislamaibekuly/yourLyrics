pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Effects
import "SolariumMaterials.js" as Materials
import "SolariumSprings.js" as Springs

// Live Metal-accelerated Apple Liquid Glass surface with continuous-corner SDF,
// dual-layer refraction, broad blur-fill, vibrant directional rim lighting,
// and full interactive press-spring + rubber-band drag stretch.
Item {
    id: root

    property Item backdropSource: null
    property string material: "regular" // "regular" | "clear" | "thumb"
    property bool dark: true
    property real glassAppearance: typeof appSettings !== "undefined" ? appSettings.glassAppearance : 0.5
    property real cornerRadius: height * 0.5
    property var tintColor: null // optional [r, g, b, a]
    // Opaque colour behind backdropSource when that item has no background
    // of its own (e.g. a scroll view inside a sheet). Transparent = none.
    property color backdropColor: "transparent"
    property real capturePad: 24
    property real magnification: material === "thumb" ? 1.3 : 1.0
    property bool liveCapture: true

    // Optional fixed raster size so animating/morphing controls never reallocate
    // the Metal mipmap texture every frame.
    property real fixedTextureWidth: 0
    property real fixedTextureHeight: 0

    // Optional custom primary shape rect + 2nd smooth-union blob (for MenuView morph)
    property bool useCustomShapes: false
    property vector2d primaryOffset: Qt.vector2d(0, 0)
    property vector2d primarySize: Qt.vector2d(width, height)
    property vector2d auxOffset: Qt.vector2d(0, 0)
    property vector2d auxSize: Qt.vector2d(0, 0)
    property real auxRadius: 0
    property real auxOpacity: 0
    property real smoothK: 0
    // Glass materialization progress (0..1) using a 3-curve reveal:
    // at 1.0 all weights are 1.0; mid-morph dips turn the droplet clearer & more liquid.
    property real glassOpacity: 1.0
    // 0 leaves only the bent light and the rim: no frost and no tint.
    property real body: 1.0
    readonly property real _glassInv: 1.0 - Springs.clamp(glassOpacity, 0.0, 1.0)
    readonly property real _optU: Springs.clamp(_glassInv / 0.55, 0.0, 1.0)
    readonly property real _opticalWeight: 1.0 - 0.75 * (_optU * _optU * (3.0 - 2.0 * _optU))
    readonly property real _faceU: Springs.clamp((_glassInv - 0.20) / 0.52, 0.0, 1.0)
    readonly property real _faceWeight: 1.0 - (_faceU * _faceU * (3.0 - 2.0 * _faceU))
    readonly property real _rimU: Springs.clamp((_glassInv - 0.50) * 2.0, 0.0, 1.0)
    readonly property real _rimWeight: 1.0 - (_rimU * _rimU * (3.0 - 2.0 * _rimU))

    // Interactive press-spring + rubber-band stretch state (port of glass-view.js)
    property bool menuTouchPhysics: false
    property real menuAnchorY: 0.0
    property vector2d touchBoundsOffset: Qt.vector2d(0, 0)
    property vector2d touchBoundsSize: Qt.vector2d(0, 0)
    property real pressScaleAmount: 0.055
    property real pressTranslateAmount: 7.0
    // Points the longer side grows on a plain press (capped by pressScaleAmount)
    property real pressGrowPx: 8.0
    property real pressInflate: 0.0
    // Override the material's corner shape: 2.0 = circular ends (a true capsule),
    // 4.0 = continuous squircle corners. <= 0 keeps the material's own.
    property real cornerRoundnessOverride: -1
    // Press spring timing (defaults are the Solarium pill feel).
    property real pressInResponse: 0.62
    property real pressInDamping: 0.58
    property real pressOutResponse: 0.59
    property real pressOutDamping: 0.50
    property real pressProgress: 0.0
    property real pressGlowScale: 1.0
    property vector2d touchPoint: Qt.vector2d(width * 0.5, height * 0.5)
    property vector2d pressStretch: Qt.vector2d(0, 0)

    // Menu touch-physics live outputs (used when menuTouchPhysics is true)
    property real _menuScaleX: 1.0
    property real _menuScaleY: 1.0
    property real _menuTx: 0.0
    property real _menuTy: 0.0
    property var _menuTouch: null

    // Exposed host transform outputs calibrated in logical pixels (pure reactive bindings)
    readonly property real hostTx: menuTouchPhysics ? _menuTx : (pressStretch.x * pressTranslateAmount)
    readonly property real hostTy: menuTouchPhysics ? _menuTy : (pressStretch.y * pressTranslateAmount)
    readonly property real _hostW: Math.max(width > 0 ? width : 120, 24)
    readonly property real _hostH: Math.max(height > 0 ? height : 34, 24)
    readonly property real _baseScale: 1.0 + Math.min(pressScaleAmount, pressGrowPx / Math.max(_hostW, _hostH)) * pressProgress
    readonly property real _ax: Math.min(Math.abs(pressStretch.x), 1.25)
    readonly property real _ay: Math.min(Math.abs(pressStretch.y), 1.25)
    readonly property real _gainX: Math.min(0.068, 11.0 / _hostW)
    readonly property real _gainY: Math.min(0.068, 11.0 / _hostH)
    // Stretch along the drag, squash hard across it (cross-axis squash is
    // ~1.4x the along-axis gain, so a sideways drag visibly flattens).
    readonly property real _crossSquash: 1.4
    readonly property real hostScaleX: menuTouchPhysics
        ? _menuScaleX
        : (_baseScale * (1.0 + _gainX * _ax - _gainY * _crossSquash * _ay))
    readonly property real hostScaleY: menuTouchPhysics
        ? _menuScaleY
        : (_baseScale * (1.0 + _gainY * _ay - _gainX * _crossSquash * _ax))

    // Internal spring solver state
    property real pressTarget: 0.0
    property real pressVel: 0.0
    property real stretchTargetX: 0.0
    property real stretchTargetY: 0.0
    property real stretchVelX: 0.0
    property real stretchVelY: 0.0
    property bool pressAnimating: false
    property real dragOriginX: 0.0
    property real dragOriginY: 0.0

    // Mapped center & transformed size of this view inside backdropSource (logical px)
    property real sourceCenterX: width * 0.5
    property real sourceCenterY: height * 0.5
    property real mappedW: width
    property real mappedH: height

    function _menuBoundsW() {
        if (touchBoundsSize.x > 0) return touchBoundsSize.x
        if (useCustomShapes && primarySize.x > 0) return primarySize.x
        return Math.max(1, width)
    }

    function _menuBoundsH() {
        if (touchBoundsSize.y > 0) return touchBoundsSize.y
        if (useCustomShapes && primarySize.y > 0) return primarySize.y
        return Math.max(1, height)
    }

    function _ensureMenuTouch() {
        if (_menuTouch) return _menuTouch
        const w = _menuBoundsW()
        const h = _menuBoundsH()
        _menuTouch = {
            pressed: false,
            origLocalX: w * 0.5,
            origLocalY: h * 0.5,
            curLocalX: w * 0.5,
            curLocalY: h * 0.5,
            pullX: 0.0,
            pullY: 0.0,
            scaleX: Springs.makeAnalyticalSpring(1.0, 1.0, 0.15, 0.50),
            scaleY: Springs.makeAnalyticalSpring(1.0, 1.0, 0.15, 0.50),
            tx: Springs.makeAnalyticalSpring(0.0, 0.0, 0.15, 0.50),
            ty: Springs.makeAnalyticalSpring(0.0, 0.0, 0.15, 0.50),
            pullImpulseY: Springs.makeAnalyticalSpring(0.0, 0.0, 0.574, 0.548),
            touchX: Springs.makeAnalyticalSpring(w * 0.5, w * 0.5, 0.15, 1.0),
            touchY: Springs.makeAnalyticalSpring(h * 0.5, h * 0.5, 0.15, 1.0),
            glowStrength: Springs.makeAnalyticalSpring(0.0, 0.0, 0.10, 1.0),
            glowRadius: Springs.makeAnalyticalSpring(1.0, 1.0, 0.10, 1.0)
        }
        return _menuTouch
    }

    function _snapSpring(s, val) {
        s.value = val
        s.target = val
        s.velocity = 0.0
        s.x0 = val
        s.v0 = 0.0
        s.elapsed = 0.0
    }

    function _retargetIfNeeded(s, tgt, resp, zeta) {
        if (s.target !== tgt || Math.abs(s.response - resp) > 1e-6 || Math.abs(s.zeta - zeta) > 1e-6)
            Springs.retargetAnalyticalSpring(s, tgt, resp, zeta)
    }

    function resetPress() {
        pressAnimating = false
        pressTarget = 0.0
        pressVel = 0.0
        pressProgress = 0.0
        pressGlowScale = 1.0
        pressStretch = Qt.vector2d(0, 0)
        stretchTargetX = 0.0
        stretchTargetY = 0.0
        stretchVelX = 0.0
        stretchVelY = 0.0
        _menuScaleX = 1.0
        _menuScaleY = 1.0
        _menuTx = 0.0
        _menuTy = 0.0
        if (_menuTouch) {
            const mt = _menuTouch
            mt.pressed = false
            mt.pullX = 0.0
            mt.pullY = 0.0
            _snapSpring(mt.scaleX, 1.0)
            _snapSpring(mt.scaleY, 1.0)
            _snapSpring(mt.tx, 0.0)
            _snapSpring(mt.ty, 0.0)
            _snapSpring(mt.pullImpulseY, 0.0)
            _snapSpring(mt.glowStrength, 0.0)
            _snapSpring(mt.glowRadius, 1.0)
        }
    }

    // Pass stable untransformed parent/window-space (gx, gy) for drag delta
    function beginPress(gx, gy, lx, ly) {
        dragOriginX = gx
        dragOriginY = gy
        if (menuTouchPhysics) {
            const mt = _ensureMenuTouch()
            const w = _menuBoundsW()
            const h = _menuBoundsH()
            const localX = lx !== undefined ? lx : w * 0.5
            const localY = ly !== undefined ? ly : h * 0.5
            mt.pressed = true
            mt.origLocalX = localX
            mt.origLocalY = localY
            mt.curLocalX = localX
            mt.curLocalY = localY
            mt.pullX = 0.0
            mt.pullY = 0.0
            const cx = Springs.clamp(localX, 0.0, w)
            const cy = Springs.clamp(localY, 0.0, h)
            _snapSpring(mt.touchX, cx)
            _snapSpring(mt.touchY, cy)
            _snapSpring(mt.pullImpulseY, 0.0)
            _retargetIfNeeded(mt.glowStrength, 0.50, 0.10, 1.0)
            _retargetIfNeeded(mt.glowRadius, 1.0, 0.10, 1.0)
            touchPoint = Qt.vector2d(cx + touchBoundsOffset.x, cy + touchBoundsOffset.y)
            pressAnimating = true
            return
        }
        touchPoint = Qt.vector2d(lx !== undefined ? lx : width * 0.5, ly !== undefined ? ly : height * 0.5)
        pressTarget = 1.0
        stretchTargetX = 0.0
        stretchTargetY = 0.0
        pressAnimating = true
    }

    function updatePress(gx, gy, lx, ly) {
        if (menuTouchPhysics) {
            const mt = _ensureMenuTouch()
            const w = _menuBoundsW()
            const h = _menuBoundsH()
            const localX = lx !== undefined ? lx : w * 0.5
            const localY = ly !== undefined ? ly : h * 0.5
            if (!mt.pressed) {
                beginPress(gx, gy, localX, localY)
                return
            }
            mt.curLocalX = localX
            mt.curLocalY = localY
            mt.pullX = gx - dragOriginX
            mt.pullY = gy - dragOriginY
            const cx = Springs.clamp(localX, 0.0, w)
            const cy = Springs.clamp(localY, 0.0, h)
            _retargetIfNeeded(mt.touchX, cx, 0.15, 1.0)
            _retargetIfNeeded(mt.touchY, cy, 0.15, 1.0)
            const dist = Math.hypot(localX - mt.origLocalX, localY - mt.origLocalY)
            _retargetIfNeeded(mt.glowStrength, dist > 50.0 ? 0.25 : 0.50, 0.50, 1.0)
            _retargetIfNeeded(mt.glowRadius, dist > 50.0 ? 2.0 : 1.0, 0.50, 1.0)
            _retargetIfNeeded(mt.pullImpulseY, mt.pullY, 0.574, 0.548)
            pressAnimating = true
            return
        }
        if (lx !== undefined && ly !== undefined)
            touchPoint = Qt.vector2d(lx, ly)
        pressTarget = 1.0
        stretchTargetX = Springs.rubberBandPull(gx - dragOriginX, 48.0)
        stretchTargetY = Springs.rubberBandPull(gy - dragOriginY, 36.0)
        pressAnimating = true
    }

    function endPress() {
        if (menuTouchPhysics) {
            if (!_menuTouch) return
            const mt = _menuTouch
            mt.pressed = false
            mt.pullX = 0.0
            mt.pullY = 0.0
            _retargetIfNeeded(mt.scaleX, 1.0, 0.60, 0.50)
            _retargetIfNeeded(mt.scaleY, 1.0, 0.60, 0.50)
            _retargetIfNeeded(mt.tx, 0.0, 0.60, 0.50)
            _retargetIfNeeded(mt.ty, 0.0, 0.60, 0.50)
            _retargetIfNeeded(mt.pullImpulseY, 0.0, 0.574, 0.548)
            _retargetIfNeeded(mt.glowStrength, 0.0, 0.50, 1.0)
            pressAnimating = true
            return
        }
        pressTarget = 0.0
        stretchTargetX = 0.0
        stretchTargetY = 0.0
        pressAnimating = true
    }

    // Interactive press & drag-stretch spring driver
    FrameAnimation {
        running: root.pressAnimating
        onTriggered: {
            if (root.menuTouchPhysics) {
                const mt = root._ensureMenuTouch()
                const dt = Math.min(frameTime, 0.05)

                // Step vertical drag-impulse spring first so its velocity drives vertical bounce
                Springs.stepAnalyticalSpring(mt.pullImpulseY, dt)

                if (mt.pressed) {
                    const w = root._menuBoundsW()
                    const h = root._menuBoundsH()
                    const clampedX = Springs.clamp(mt.curLocalX, 0.0, w)
                    const clampedY = Springs.clamp(mt.curLocalY, 0.0, h)

                    let sxDelta = 0.0
                    if (mt.pullX !== 0.0) {
                        const dragInX = Math.abs(clampedX - mt.origLocalX)
                        const excessX = Math.abs(mt.pullX) - dragInX
                        sxDelta = ((dragInX / w) * 40.0 + excessX) / 6000.0
                    }
                    let syDelta = 0.0
                    if (mt.pullY !== 0.0) {
                        const dragInY = Math.abs(clampedY - mt.origLocalY)
                        const excessY = Math.abs(mt.pullY) - dragInY
                        syDelta = ((dragInY / h) * 40.0 + excessY) / 6000.0
                    }

                    const dirSign = 1.0 - 2.0 * Springs.clamp(root.menuAnchorY, 0.0, 1.0)
                    const verticalBounce = 1.0 + dirSign * (mt.pullImpulseY.velocity / 8000.0) * (32.0 / h)

                    const targetScaleX = Springs.clamp(1.0 + sxDelta - syDelta, 0.90, 1.10)
                    const targetScaleY = Springs.clamp((1.0 - sxDelta + syDelta) * verticalBounce, 0.90, 1.10)
                    const signX = mt.pullX < 0.0 ? -1.0 : 1.0
                    const signY = mt.pullY < 0.0 ? -1.0 : 1.0
                    const targetTx = signX * (w * sxDelta)
                    const targetTy = signY * (h * syDelta) + (1.0 - verticalBounce) * h * (-0.70) * dirSign

                    root._retargetIfNeeded(mt.scaleX, targetScaleX, 0.15, 0.50)
                    root._retargetIfNeeded(mt.scaleY, targetScaleY, 0.15, 0.50)
                    root._retargetIfNeeded(mt.tx, targetTx, 0.15, 0.50)
                    root._retargetIfNeeded(mt.ty, targetTy, 0.15, 0.50)
                }

                Springs.stepAnalyticalSpring(mt.scaleX, dt)
                Springs.stepAnalyticalSpring(mt.scaleY, dt)
                Springs.stepAnalyticalSpring(mt.tx, dt)
                Springs.stepAnalyticalSpring(mt.ty, dt)
                Springs.stepAnalyticalSpring(mt.touchX, dt)
                Springs.stepAnalyticalSpring(mt.touchY, dt)
                Springs.stepAnalyticalSpring(mt.glowStrength, dt)
                Springs.stepAnalyticalSpring(mt.glowRadius, dt)

                root._menuScaleX = mt.scaleX.value
                root._menuScaleY = mt.scaleY.value
                root._menuTx = mt.tx.value
                root._menuTy = mt.ty.value
                root.touchPoint = Qt.vector2d(
                    mt.touchX.value + root.touchBoundsOffset.x,
                    mt.touchY.value + root.touchBoundsOffset.y)
                root.pressProgress = Springs.clamp(mt.glowStrength.value * 2.0, 0.0, 1.0)
                root.pressGlowScale = Math.max(0.25, mt.glowRadius.value)

                if (!mt.pressed
                    && Springs.isAnalyticalSettled(mt.scaleX, 0.0004, 0.004)
                    && Springs.isAnalyticalSettled(mt.scaleY, 0.0004, 0.004)
                    && Springs.isAnalyticalSettled(mt.tx, 0.05, 0.5)
                    && Springs.isAnalyticalSettled(mt.ty, 0.05, 0.5)
                    && Springs.isAnalyticalSettled(mt.pullImpulseY, 0.5, 5.0)
                    && Springs.isAnalyticalSettled(mt.touchX, 0.25, 2.0)
                    && Springs.isAnalyticalSettled(mt.touchY, 0.25, 2.0)
                    && Springs.isAnalyticalSettled(mt.glowStrength, 0.001, 0.01)
                    && Springs.isAnalyticalSettled(mt.glowRadius, 0.005, 0.05)) {
                    root._menuScaleX = 1.0
                    root._menuScaleY = 1.0
                    root._menuTx = 0.0
                    root._menuTy = 0.0
                    root.pressProgress = 0.0
                    root.pressAnimating = false
                }
                root.syncSourceRect()
                return
            }

            const pressing = root.pressTarget > 0.5
            const pRes = Springs.stepResponseSpring(
                root.pressProgress, root.pressVel, root.pressTarget,
                pressing ? root.pressInResponse : root.pressOutResponse, pressing ? root.pressInDamping : root.pressOutDamping, frameTime, 0.002, 0.01)
            const sxRes = Springs.stepResponseSpring(
                root.pressStretch.x, root.stretchVelX, root.stretchTargetX,
                pressing ? root.pressInResponse : root.pressOutResponse, pressing ? root.pressInDamping : root.pressOutDamping, frameTime, 0.002, 0.01)
            const syRes = Springs.stepResponseSpring(
                root.pressStretch.y, root.stretchVelY, root.stretchTargetY,
                pressing ? root.pressInResponse : root.pressOutResponse, pressing ? root.pressInDamping : root.pressOutDamping, frameTime, 0.002, 0.01)

            root.pressProgress = Springs.clamp(pRes.value, -0.05, 1.35)
            root.pressVel = pRes.velocity
            root.pressStretch = Qt.vector2d(
                Springs.clamp(sxRes.value, -1.35, 1.35),
                Springs.clamp(syRes.value, -1.35, 1.35))
            root.stretchVelX = sxRes.velocity
            root.stretchVelY = syRes.velocity
            if (pRes.settled && sxRes.settled && syRes.settled)
                root.pressAnimating = false
            root.syncSourceRect()
        }
    }

    function syncSourceRect() {
        if (!backdropSource) return
        const p0 = root.mapToItem(backdropSource, 0, 0)
        const p1 = root.mapToItem(backdropSource, width, height)
        if (isFinite(p0.x) && isFinite(p0.y) && isFinite(p1.x) && isFinite(p1.y)) {
            sourceCenterX = (p0.x + p1.x) * 0.5
            sourceCenterY = (p0.y + p1.y) * 0.5
            mappedW = Math.max(1, Math.abs(p1.x - p0.x))
            mappedH = Math.max(1, Math.abs(p1.y - p0.y))
        }
    }

    onXChanged: syncSourceRect()
    onYChanged: syncSourceRect()
    onWidthChanged: syncSourceRect()
    onHeightChanged: syncSourceRect()
    onVisibleChanged: if (visible) syncSourceRect()
    onBackdropSourceChanged: syncSourceRect()
    Component.onCompleted: syncSourceRect()

    // Keep sourceRect synced when an ancestor moves (window resize, drag, sheet/menu anim)
    Timer {
        interval: 32
        repeat: true
        running: root.visible && root.backdropSource !== null && root.liveCapture
        onTriggered: root.syncSourceRect()
    }

    readonly property real dpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * appSettings.uiScale
    readonly property real pad: Math.max(0, capturePad)
    readonly property real shaderW: Math.max(1, width + pad * 2)
    readonly property real shaderH: Math.max(1, height + pad * 2)

    // Magnification zooms the captured region toward the control center (used by thumb lens)

    // Frost: one real Gaussian pass over the capture (like a blur pyramid),
    // instead of approximating blur per pixel from box-filtered mips.
    readonly property real frostRadius: Materials.frostRadius(material, glassAppearance)
    readonly property bool useFrost: frostRadius > 0.5
    // A Gaussian needs ~2.8x its radius of real backdrop around the shape,
    // otherwise edge samples clamp and smear (the streaks along the rim).
    // MultiEffect's blurMax is its full reach in px (Gaussian sigma is far
    // smaller), so ~3.5x the visual frost radius.
    readonly property real frostReach: Math.min(64, Math.round(frostRadius * 3.5))
    readonly property real captureExtra: useFrost
        ? Math.max(0, Math.ceil(Math.max(frostRadius * 2.8, frostReach)) - pad) : 0

    readonly property real capW: (mappedW + (pad + captureExtra) * 2) / Math.max(0.25, magnification)
    readonly property real capH: (mappedH + (pad + captureExtra) * 2) / Math.max(0.25, magnification)
    readonly property real capX: sourceCenterX - capW * 0.5
    readonly property real capY: sourceCenterY - capH * 0.5

    readonly property real captureLogicalW: (fixedTextureWidth > 0 ? fixedTextureWidth : shaderW) + captureExtra * 2
    readonly property real captureLogicalH: (fixedTextureHeight > 0 ? fixedTextureHeight : shaderH) + captureExtra * 2
    readonly property int texW: Math.max(16, Math.round(captureLogicalW * dpr))
    readonly property int texH: Math.max(16, Math.round(captureLogicalH * dpr))

    readonly property real ctrlW: useCustomShapes ? Math.max(1, primarySize.x) : Math.max(1, width)
    readonly property real ctrlH: useCustomShapes ? Math.max(1, primarySize.y) : Math.max(1, height)
    readonly property var optics: Materials.resolve(
        material, dark, shaderW + captureExtra * 2, shaderH + captureExtra * 2, texW, texH, tintColor, glassAppearance, ctrlW, ctrlH)

    ShaderEffectSource {
        id: backdropCapture
        visible: false
        sourceItem: root.backdropSource
        sourceRect: Qt.rect(root.capX, root.capY, root.capW, root.capH)
        textureSize: Qt.size(root.texW, root.texH)
        mipmap: root.material !== "thumb"
        smooth: true
        live: root.visible && root.liveCapture && root.backdropSource !== null
    }

    MultiEffect {
        id: frostEffect
        visible: false
        width: root.captureLogicalW
        height: root.captureLogicalH
        source: root.useFrost ? backdropCapture : null
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1.0
        blurMax: root.frostReach
        blurMultiplier: 0.0
    }

    ShaderEffectSource {
        id: frostCapture
        visible: false
        sourceItem: root.useFrost ? frostEffect : null
        textureSize: Qt.size(root.texW, root.texH)
        smooth: true
        live: backdropCapture.live && root.useFrost
    }

    ShaderEffect {
        id: glassShader
        x: -root.pad
        y: -root.pad
        width: root.shaderW
        height: root.shaderH
        visible: root.backdropSource !== null && root.width > 0 && root.height > 0
        opacity: root._rimWeight
        blending: true
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/solarium_glass.frag.qsb"

        property var sourceTex: backdropCapture
        property var frostTex: root.useFrost ? frostCapture : backdropCapture
        property real useFrost: root.useFrost ? 1.0 : 0.0
        property vector2d captureExtra: Qt.vector2d(root.captureExtra, root.captureExtra)
        property color backdropFill: root.backdropColor
        property real pressGlowScale: root.pressGlowScale

        // Geometry & interaction
        property vector2d resolution: Qt.vector2d(root.shaderW, root.shaderH)
        property vector2d shapeOffset: root.useCustomShapes
            ? Qt.vector2d(root.primaryOffset.x + root.pad, root.primaryOffset.y + root.pad)
            : Qt.vector2d(root.pad, root.pad)
        property vector2d shapeSize: root.useCustomShapes
            ? Qt.vector2d(Math.max(1, root.primarySize.x), Math.max(1, root.primarySize.y))
            : Qt.vector2d(Math.max(1, root.width), Math.max(1, root.height))
        property real contentsScale: root.dpr
        property real cornerRadius: root.cornerRadius
        property real cornerRoundness: root.cornerRoundnessOverride > 0 ? root.cornerRoundnessOverride : root.optics.cornerRoundness
        property vector2d touchPoint: Qt.vector2d(root.touchPoint.x + root.pad, root.touchPoint.y + root.pad)
        property real pressProgress: root.pressProgress
        property real pressGlow: root.optics.pressGlow
        property vector2d pressStretch: root.pressStretch
        property real pressInflate: root.pressInflate
        property vector2d auxOffset: Qt.vector2d(root.auxOffset.x + root.pad, root.auxOffset.y + root.pad)
        property vector2d auxSize: root.auxSize
        property real auxRadius: root.auxRadius
        property real auxOpacity: root.auxOpacity
        property real smoothK: root.smoothK

        // Backdrop sampling & refraction
        property vector2d sourceExtent: Qt.vector2d(root.texW, root.texH)
        property real lastMip: root.material === "thumb" ? 0.0
                             : Math.max(0, Math.floor(Math.log2(Math.max(root.texW, root.texH))))
        property real innerRefractionAmount: root.optics.innerRefractionAmount * root._opticalWeight
        property real innerRefractionInvH: root.optics.innerRefractionInvH
        property real outerRefractionAmount: root.optics.outerRefractionAmount * root._opticalWeight
        property real outerRefractionInvH: root.optics.outerRefractionInvH
        property real refractionThresh0: root.optics.refractionThresh0
        property real refractionThresh1: root.optics.refractionThresh1
        property real refractionOpacity: root.optics.refractionOpacity
        property real hasOuterRefraction: root.optics.hasOuterRefraction

        // Blur & broad blur-fill
        property real blurRadius: root.optics.blurRadius * root.body
        property vector4d blurAlpha: root.optics.blurAlpha
        property vector4d blurDistance: root.optics.blurDistance
        property real blurFillEnabled: root.optics.blurFillEnabled
        property real blurFillBlurRadius: root.optics.blurFillBlurRadius
        property real blurFillLightenOpacity: root.optics.blurFillLightenOpacity * root.body
        property real blurFillDarkenOpacity: root.optics.blurFillDarkenOpacity * root.body
        property real blurFillNormalOpacity: root.optics.blurFillNormalOpacity * root.body

        // Chromatic aberration
        property real hasAberration: root.optics.hasAberration
        property real aberrationAmount: root.optics.aberrationAmount * root._opticalWeight
        property real invAberrationHeight: root.optics.invAberrationHeight
        property vector2d aberrationDirection: root.optics.aberrationDirection

        // Face color grading
        property vector4d faceCM0: root.optics.faceCM0
        property vector4d faceCM1: root.optics.faceCM1
        property vector4d faceCM2: root.optics.faceCM2
        property real faceOpacity: root.optics.faceOpacity * root._faceWeight * root.body
        property real faceMaxLumaComplement: root.optics.faceMaxLumaComplement
        property real preserveHue: root.optics.preserveHue

        // Backdrop key/fill edge contrast highlight
        property vector2d kfDirection: root.optics.kfDirection
        property real kfHeight: root.optics.kfHeight
        property real kfSpread: root.optics.kfSpread
        property real kfAmount: root.optics.kfAmount * root._opticalWeight
        property real kfEffectOffset: root.optics.kfEffectOffset
        property real kfColorBias: root.optics.kfColorBias
        property real wantsBiasCorrection: root.optics.wantsBiasCorrection

        // Specular + diffuse rim highlight
        property vector2d hlKeyDirection: root.optics.hlKeyDirection
        property vector2d hlFillDirection: root.optics.hlFillDirection
        property real hlKeyHeight: root.optics.hlKeyHeight
        property real hlFillHeight: root.optics.hlFillHeight
        property real hlKeySpread: root.optics.hlKeySpread
        property real hlFillSpread: root.optics.hlFillSpread
        property real hlKeyAmount: root.optics.hlKeyAmount
        property real hlFillAmount: root.optics.hlFillAmount
        property vector4d hlKeyColor: root.optics.hlKeyColor
        property vector4d hlFillColor: root.optics.hlFillColor
        property real hlCurvature: root.optics.hlCurvature
        property real hlEffectOffset: root.optics.hlEffectOffset
        property real hlDiffuseKeyHeight: root.optics.hlDiffuseKeyHeight
        property real hlDiffuseFillHeight: root.optics.hlDiffuseFillHeight
        property real hlDiffuseKeySpread: root.optics.hlDiffuseKeySpread
        property real hlDiffuseFillSpread: root.optics.hlDiffuseFillSpread
        property real hlDiffuseKeyAmount: root.optics.hlDiffuseKeyAmount
        property real hlDiffuseFillAmount: root.optics.hlDiffuseFillAmount
        property real hlHasDiffuse: root.optics.hlHasDiffuse
        property real hlEffectiveGain: root.optics.hlEffectiveGain
        property real hlGroupOpacity: root.optics.hlGroupOpacity * root._rimWeight
        property real hlGroupBlend: root.optics.hlGroupBlend
        property vector4d hlGroupCM0: root.optics.hlGroupCM0
        property vector4d hlGroupCM1: root.optics.hlGroupCM1
        property vector4d hlGroupCM2: root.optics.hlGroupCM2
        property vector4d hlGroupCM3: root.optics.hlGroupCM3
        property vector4d hlGroupCM4: root.optics.hlGroupCM4
    }
}
