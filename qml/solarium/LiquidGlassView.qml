pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Effects
import "SolariumMaterials.js" as Materials
import "SolariumSprings.js" as Springs

// Qt 6 QML port of src/renderer/solarium/glass-view.js:
// Live Metal-accelerated Apple Liquid Glass surface with continuous-corner SDF,
// dual-layer refraction, broad blur-fill, vibrant directional rim lighting,
// and full interactive press-spring + rubber-band drag stretch.
Item {
    id: root

    property Item backdropSource: null
    property string material: "regular" // "regular" | "clear" | "thumb"
    property bool dark: true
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

    // Interactive press-spring + rubber-band stretch state (port of glass-view.js)
    property real pressScaleAmount: 0.055
    property real pressTranslateAmount: 7.0
    // Points the longer side grows on a plain press (capped by pressScaleAmount)
    property real pressGrowPx: 8.0
    property real pressInflate: 0.0
    property real pressProgress: 0.0
    property vector2d touchPoint: Qt.vector2d(width * 0.5, height * 0.5)
    property vector2d pressStretch: Qt.vector2d(0, 0)

    // Exposed host transform outputs calibrated in physical CSS pixels (pure reactive bindings)
    readonly property real hostTx: pressStretch.x * pressTranslateAmount
    readonly property real hostTy: pressStretch.y * pressTranslateAmount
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
    readonly property real hostScaleX: _baseScale * (1.0 + _gainX * _ax - _gainY * _crossSquash * _ay)
    readonly property real hostScaleY: _baseScale * (1.0 + _gainY * _ay - _gainX * _crossSquash * _ax)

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

    // Pass stable untransformed parent/window-space (gx, gy) for drag delta
    function beginPress(gx, gy, lx, ly) {
        dragOriginX = gx
        dragOriginY = gy
        touchPoint = Qt.vector2d(lx !== undefined ? lx : width * 0.5, ly !== undefined ? ly : height * 0.5)
        pressTarget = 1.0
        stretchTargetX = 0.0
        stretchTargetY = 0.0
        pressAnimating = true
    }

    function updatePress(gx, gy, lx, ly) {
        if (lx !== undefined && ly !== undefined)
            touchPoint = Qt.vector2d(lx, ly)
        pressTarget = 1.0
        stretchTargetX = Springs.rubberBandPull(gx - dragOriginX, 48.0)
        stretchTargetY = Springs.rubberBandPull(gy - dragOriginY, 36.0)
        pressAnimating = true
    }

    function endPress() {
        pressTarget = 0.0
        stretchTargetX = 0.0
        stretchTargetY = 0.0
        pressAnimating = true
    }

    // Soft, slow springs: ~0.62 s / 0.58 damping while held, and a bouncy
    // ~0.59 s / 0.50 release that overshoots rest by ~16% before settling.
    FrameAnimation {
        running: root.pressAnimating
        onTriggered: {
            const pressing = root.pressTarget > 0.5
            const pRes = Springs.stepResponseSpring(
                root.pressProgress, root.pressVel, root.pressTarget,
                pressing ? 0.62 : 0.59, pressing ? 0.58 : 0.50, frameTime, 0.002, 0.01)
            const sxRes = Springs.stepResponseSpring(
                root.pressStretch.x, root.stretchVelX, root.stretchTargetX,
                pressing ? 0.62 : 0.59, pressing ? 0.58 : 0.50, frameTime, 0.002, 0.01)
            const syRes = Springs.stepResponseSpring(
                root.pressStretch.y, root.stretchVelY, root.stretchTargetY,
                pressing ? 0.62 : 0.59, pressing ? 0.58 : 0.50, frameTime, 0.002, 0.01)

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

    readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0
    readonly property real pad: Math.max(0, capturePad)
    readonly property real shaderW: Math.max(1, width + pad * 2)
    readonly property real shaderH: Math.max(1, height + pad * 2)

    // Magnification zooms the captured region toward the control center (used by thumb lens)

    // Frost: one real Gaussian pass over the capture (like a blur pyramid),
    // instead of approximating blur per pixel from box-filtered mips.
    readonly property real frostRadius: Materials.frostRadius(material)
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

    readonly property var optics: Materials.resolve(
        material, dark, shaderW + captureExtra * 2, shaderH + captureExtra * 2, texW, texH, tintColor)

    ShaderEffectSource {
        id: backdropCapture
        visible: false
        sourceItem: root.backdropSource
        sourceRect: Qt.rect(root.capX, root.capY, root.capW, root.capH)
        textureSize: Qt.size(root.texW, root.texH)
        mipmap: root.material !== "thumb" && !root.useFrost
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
        blending: true
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/solarium_glass.frag.qsb"

        property var sourceTex: backdropCapture
        property var frostTex: root.useFrost ? frostCapture : backdropCapture
        property real useFrost: root.useFrost ? 1.0 : 0.0
        property vector2d captureExtra: Qt.vector2d(root.captureExtra, root.captureExtra)
        property color backdropFill: root.backdropColor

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
        property real cornerRoundness: root.optics.cornerRoundness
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
        property real lastMip: (root.material === "thumb" || root.useFrost) ? 0.0
                             : Math.max(0, Math.floor(Math.log2(Math.max(root.texW, root.texH))))
        property real innerRefractionAmount: root.optics.innerRefractionAmount
        property real innerRefractionInvH: root.optics.innerRefractionInvH
        property real outerRefractionAmount: root.optics.outerRefractionAmount
        property real outerRefractionInvH: root.optics.outerRefractionInvH
        property real refractionThresh0: root.optics.refractionThresh0
        property real refractionThresh1: root.optics.refractionThresh1
        property real refractionOpacity: root.optics.refractionOpacity
        property real hasOuterRefraction: root.optics.hasOuterRefraction

        // Blur & broad blur-fill
        property real blurRadius: root.optics.blurRadius
        property vector4d blurAlpha: root.optics.blurAlpha
        property vector4d blurDistance: root.optics.blurDistance
        property real blurFillEnabled: root.optics.blurFillEnabled
        property real blurFillBlurRadius: root.optics.blurFillBlurRadius
        property real blurFillLightenOpacity: root.optics.blurFillLightenOpacity
        property real blurFillDarkenOpacity: root.optics.blurFillDarkenOpacity
        property real blurFillNormalOpacity: root.optics.blurFillNormalOpacity

        // Chromatic aberration
        property real hasAberration: root.optics.hasAberration
        property real aberrationAmount: root.optics.aberrationAmount
        property real invAberrationHeight: root.optics.invAberrationHeight
        property vector2d aberrationDirection: root.optics.aberrationDirection

        // Face color grading
        property vector4d faceCM0: root.optics.faceCM0
        property vector4d faceCM1: root.optics.faceCM1
        property vector4d faceCM2: root.optics.faceCM2
        property real faceOpacity: root.optics.faceOpacity
        property real faceMaxLumaComplement: root.optics.faceMaxLumaComplement
        property real preserveHue: root.optics.preserveHue

        // Backdrop key/fill edge contrast highlight
        property vector2d kfDirection: root.optics.kfDirection
        property real kfHeight: root.optics.kfHeight
        property real kfSpread: root.optics.kfSpread
        property real kfAmount: root.optics.kfAmount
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
        property real hlGroupOpacity: root.optics.hlGroupOpacity
        property real hlGroupBlend: root.optics.hlGroupBlend
        property vector4d hlGroupCM0: root.optics.hlGroupCM0
        property vector4d hlGroupCM1: root.optics.hlGroupCM1
        property vector4d hlGroupCM2: root.optics.hlGroupCM2
        property vector4d hlGroupCM3: root.optics.hlGroupCM3
        property vector4d hlGroupCM4: root.optics.hlGroupCM4
    }
}
