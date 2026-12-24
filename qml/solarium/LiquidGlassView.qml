pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import QtQuick.Effects
import YourLyrics 1.0

Item {
    id: root

    property Item backdropSource: null
    property string material: "regular"
    property bool dark: true
    property real glassAppearance: typeof appSettings !== "undefined" ? appSettings.glassAppearance : 0.5
    property real cornerRadius: height * 0.5
    property var tintColor: null
    property color backdropColor: "transparent"
    property real capturePad: 24
    property real magnification: material === "thumb" ? 1.3 : 1.0
    property bool liveCapture: true

    property real fixedTextureWidth: 0
    property real fixedTextureHeight: 0

    property bool useCustomShapes: false
    property vector2d primaryOffset: Qt.vector2d(0, 0)
    property vector2d primarySize: Qt.vector2d(width, height)
    property vector2d auxOffset: Qt.vector2d(0, 0)
    property vector2d auxSize: Qt.vector2d(0, 0)
    property real auxRadius: 0
    property real auxOpacity: 0
    property real smoothK: 0
    property real glassOpacity: 1.0
    property real body: 1.0

    property bool menuTouchPhysics: false
    property real menuAnchorY: 0.0
    property vector2d touchBoundsOffset: Qt.vector2d(0, 0)
    property vector2d touchBoundsSize: Qt.vector2d(0, 0)
    property real pressScaleAmount: 0.055
    property real pressTranslateAmount: 7.0
    property real pressGrowPx: 8.0
    property real pressInflate: 0.0
    property real cornerRoundnessOverride: -1
    property real pressInResponse: 0.62
    property real pressInDamping: 0.58
    property real pressOutResponse: 0.59
    property real pressOutDamping: 0.50
    property real pressProgress: pSpring.value
    property real pressGlowScale: 1.0
    property vector2d touchPoint: Qt.vector2d(width * 0.5, height * 0.5)
    property vector2d pressStretch: Qt.vector2d(0, 0)

    property Item extraItem: null
    property bool extraLive: false
    property rect extraRect: Qt.rect(0, 0, 0, 0)
    property real blurOverride: -1
    property real refHOverride: -1
    property real refAOverride: -1
    property bool chroma: false
    property real saturationOverride: -1
    property color surfaceColor: "transparent"
    property color surface2Color: "transparent"
    property real highlightAlpha: 1.0
    property bool ambientHighlight: false
    property real highlightWidth: 0.5
    property real innerShadowAlpha: 0.0
    property real innerShadowRadius: 8.0
    property real pressGlowRadius: 0.0
    property bool depthEffect: false
    property bool offscreen: false

    property bool _pressed: false
    property real _dragOriginX: 0.0
    property real _dragOriginY: 0.0

    Spring { id: pSpring; damping: 0.5; stiffness: 300; target: root._pressed ? 1.0 : 0.0 }
    Spring { id: oxSpring; damping: 0.5; stiffness: 300 }
    Spring { id: oySpring; damping: 0.5; stiffness: 300 }

    readonly property bool _animating: root._pressed || root.extraLive || pSpring.running || oxSpring.running || oySpring.running
    readonly property real _ctrlW: Math.max(1, useCustomShapes ? primarySize.x : width)
    readonly property real _ctrlH: Math.max(1, useCustomShapes ? primarySize.y : height)
    readonly property real _minDim: Math.max(1, Math.min(_ctrlW, _ctrlH))
    readonly property real _maxDim: Math.max(1, Math.max(_ctrlW, _ctrlH))
    readonly property real _angle: Math.atan2(oySpring.value, oxSpring.value)
    readonly property real _baseScale: 1.0 + Math.min(pressScaleAmount, Math.max(4.0, pressGrowPx) / _ctrlH) * pSpring.value

    readonly property real hostTx: _minDim * Math.tanh(0.05 * oxSpring.value / _minDim)
    readonly property real hostTy: _minDim * Math.tanh(0.05 * oySpring.value / _minDim)
    readonly property real hostScaleX: _baseScale + (4.0 / _ctrlH) * Math.abs(Math.cos(_angle) * oxSpring.value / _maxDim) * Math.min(1.0, _ctrlW / _ctrlH)
    readonly property real hostScaleY: _baseScale + (4.0 / _ctrlH) * Math.abs(Math.sin(_angle) * oySpring.value / _maxDim) * Math.min(1.0, _ctrlH / _ctrlW)

    function resetPress() {
        _pressed = false
        pSpring.snap(0.0)
        oxSpring.snap(0.0)
        oySpring.snap(0.0)
        pressStretch = Qt.vector2d(0, 0)
    }

    function beginPress(gx, gy, lx, ly) {
        _dragOriginX = gx
        _dragOriginY = gy
        _pressed = true
        oxSpring.snap(0.0)
        oySpring.snap(0.0)
        touchPoint = Qt.vector2d(
            lx !== undefined ? lx : width * 0.5,
            ly !== undefined ? ly : height * 0.5)
        syncSourceRect()
    }

    function updatePress(gx, gy, lx, ly) {
        if (!_pressed) {
            beginPress(gx, gy, lx, ly)
            return
        }
        if (lx !== undefined && ly !== undefined)
            touchPoint = Qt.vector2d(lx, ly)
        oxSpring.snap(gx - _dragOriginX)
        oySpring.snap(gy - _dragOriginY)
        syncSourceRect()
    }

    function endPress() {
        _pressed = false
        oxSpring.target = 0.0
        oySpring.target = 0.0
    }

    property real sourceCenterX: width * 0.5
    property real sourceCenterY: height * 0.5
    property real mappedW: width
    property real mappedH: height
    property int _settleFrames: 6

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

    function _requestSettle() {
        _settleFrames = 6
        syncSourceRect()
    }

    onXChanged: _requestSettle()
    onYChanged: _requestSettle()
    onWidthChanged: _requestSettle()
    onHeightChanged: _requestSettle()
    onVisibleChanged: if (visible) _requestSettle()
    onBackdropSourceChanged: _requestSettle()
    Component.onCompleted: _requestSettle()

    FrameAnimation {
        running: root._animating || root._settleFrames > 0
        onTriggered: {
            root.syncSourceRect()
            if (root._settleFrames > 0) root._settleFrames -= 1
        }
    }

    Timer {
        interval: 64
        repeat: true
        running: root.visible && root.backdropSource !== null && root.liveCapture && !root._animating && root._settleFrames === 0
        onTriggered: root.syncSourceRect()
    }

    readonly property real dpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * (typeof appSettings !== "undefined" ? appSettings.uiScale : 1.0)
    readonly property real pad: Math.max(0, capturePad)
    readonly property real capW: (mappedW + pad * 2) / Math.max(0.25, magnification)
    readonly property real capH: (mappedH + pad * 2) / Math.max(0.25, magnification)
    readonly property real capX: sourceCenterX - capW * 0.5
    readonly property real capY: sourceCenterY - capH * 0.5
    readonly property real captureLogicalW: fixedTextureWidth > 0 ? fixedTextureWidth : Math.max(1, width + pad * 2)
    readonly property real captureLogicalH: fixedTextureHeight > 0 ? fixedTextureHeight : Math.max(1, height + pad * 2)
    readonly property int texW: Math.max(16, Math.round(captureLogicalW * dpr))
    readonly property int texH: Math.max(16, Math.round(captureLogicalH * dpr))

    readonly property real _effBlur: blurOverride >= 0
        ? blurOverride
        : (material === "thumb" ? 0.0
           : material === "clear" ? 2.0
           : material === "alert" ? 8.0 + 4.0 * glassAppearance
           : 2.0 + 6.0 * glassAppearance)
    readonly property bool _useBlurTex: _effBlur > 0.5
    readonly property real _effRefH: refHOverride >= 0
        ? refHOverride
        : (material === "alert" ? 20.0 : Math.min(24.0, Math.max(8.0, _minDim * 0.25)))
    readonly property real _effRefA: refAOverride >= 0
        ? refAOverride
        : (material === "alert" ? 24.0 : 24.0)
    readonly property real _effSat: saturationOverride >= 0 ? saturationOverride : 1.5
    readonly property color _resolvedTint: (tintColor && tintColor.length >= 4)
        ? Qt.rgba(tintColor[0], tintColor[1], tintColor[2], tintColor[3])
        : "transparent"
    readonly property color _resolvedSurface: surfaceColor.a > 0.001
        ? surfaceColor
        : (material === "clear" || material === "thumb"
           ? "transparent"
           : (dark
              ? Qt.rgba(0.08, 0.08, 0.09, 0.14 + 0.26 * glassAppearance)
              : Qt.rgba(0.98, 0.98, 0.99, 0.18 + 0.24 * glassAppearance)))

    ShaderEffectSource {
        id: backdropCapture
        visible: false
        sourceItem: root.backdropSource
        sourceRect: Qt.rect(root.capX, root.capY, root.capW, root.capH)
        textureSize: Qt.size(root.texW, root.texH)
        smooth: true
        live: root.backdropSource !== null && (((root.visible || root.offscreen) && root.liveCapture) || root._settleFrames > 0 || root._animating)
    }

    MultiEffect {
        id: blurEffect
        visible: false
        width: Math.max(1, Math.round(root.captureLogicalW * 0.5))
        height: Math.max(1, Math.round(root.captureLogicalH * 0.5))
        source: root._useBlurTex ? backdropCapture : null
        autoPaddingEnabled: false
        blurEnabled: root._useBlurTex
        blur: Math.max(0.0, Math.min(1.0, root._effBlur / 16.0))
        blurMax: 32
    }

    ShaderEffectSource {
        id: blurCapture
        visible: false
        width: blurEffect.width
        height: blurEffect.height
        sourceItem: root._useBlurTex ? blurEffect : null
        smooth: true
        live: backdropCapture.live && root._useBlurTex
    }

    ShaderEffectSource {
        id: extraCapture
        visible: false
        sourceItem: root.extraItem
        textureSize: root.extraItem
            ? Qt.size(Math.max(1, Math.round(root.extraItem.width * root.dpr)),
                      Math.max(1, Math.round(root.extraItem.height * root.dpr)))
            : Qt.size(0, 0)
        smooth: true
        live: root.extraItem !== null && (root.extraLive || root._settleFrames > 0 || root._animating)
    }

    ShaderEffect {
        id: glassShader
        anchors.fill: parent
        visible: root.backdropSource !== null && root.width > 0 && root.height > 0
        opacity: Math.max(0.0, Math.min(1.0, root.glassOpacity))
        blending: true
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/liquid_glass.frag.qsb"

        property var sharpTex: backdropCapture
        property var blurredTex: root._useBlurTex ? blurCapture : backdropCapture
        property var extraTex: root.extraItem ? extraCapture : backdropCapture

        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d invTexSize: Qt.vector2d(1.0 / Math.max(1, root.captureLogicalW), 1.0 / Math.max(1, root.captureLogicalH))
        property vector2d shapeOffset: root.useCustomShapes ? root.primaryOffset : Qt.vector2d(0, 0)
        property vector2d shapeSize: root.useCustomShapes
            ? Qt.vector2d(Math.max(1, root.primarySize.x), Math.max(1, root.primarySize.y))
            : Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d auxOffset: root.auxOffset
        property vector2d auxSize: root.auxSize
        property vector4d extraRect: Qt.vector4d(root.extraRect.x, root.extraRect.y, root.extraRect.width, root.extraRect.height)
        property color surface: root._resolvedSurface
        property color surface2: root.surface2Color
        property color tint: root._resolvedTint
        property color backdropFill: root.backdropColor
        property vector2d touch: Qt.vector2d(
            Math.max(0, Math.min(width, root.touchPoint.x)),
            Math.max(0, Math.min(height, root.touchPoint.y)))
        property real pad: root.pad
        property real cornerRadius: root.cornerRadius
        property real auxRadius: root.auxRadius
        property real auxOpacity: root.useCustomShapes ? root.auxOpacity : 0.0
        property real smoothK: root.smoothK
        property real blurPx: root._effBlur
        property real blurMax: 16.0
        property real useBlurTex: root._useBlurTex ? 1.0 : 0.0
        property real refH: root._effRefH
        property real refA: root._effRefA
        property real depthEffect: root.depthEffect ? 1.0 : 0.0
        property real chroma: root.chroma ? 1.0 : 0.0
        property real saturation: root._effSat
        property real extraOn: root.extraItem ? 1.0 : 0.0
        property real highlight: root.highlightAlpha
        property real ambient: root.ambientHighlight ? 1.0 : 0.0
        property real highlightWidth: root.highlightWidth
        property real inner: root.innerShadowAlpha
        property real innerRadius: root.innerShadowRadius
        property real press: root.pressProgress
        property real pressGlowRadius: root.pressGlowRadius
        property real body: root.body
    }
}
