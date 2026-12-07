pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "SolariumSprings.js" as Springs

// Qt 6 QML port of src/renderer/solarium/slider.js + thumb.js:
// Relative hold-and-drag, rubber-band track stretch past ends, tap-to-jump
// spring (0.5s/1.0), and a resting white pill thumb (22x13) that morphs into
// a magnified refractive Liquid Glass lens (34x22) sampling the live track + backdrop.
Item {
    id: root

    property real value: 0.85
    property Item backdropSource: null
    property bool liquidGlass: true
    property bool dark: true
    property real trackHeight: 5
    property real contractedWidth: 22
    property real contractedHeight: 13
    property real expandedWidth: 34
    property real expandedHeight: 22
    property color minimumTrackColor: "#ebffffff"
    property color maximumTrackColor: "#3dffffff"
    property color thumbColor: "#ffffff"
    property color cardBgColor: "transparent"
    property bool wheelEnabled: true

    signal moved(real fraction)

    implicitWidth: 102
    implicitHeight: 22

    readonly property real fraction: Math.max(0, Math.min(1, value))
    readonly property real minCenterX: contractedWidth * 0.5
    readonly property real maxCenterX: Math.max(minCenterX, width - contractedWidth * 0.5)
    readonly property real centerRange: Math.max(0, maxCenterX - minCenterX)
    readonly property real targetCenterX: minCenterX + centerRange * fraction

    // Gesture, position spring, and ThumbMorph spring state (matching slider.js + thumb.js)
    property bool dragging: false
    property real thumbCenterX: minCenterX
    property real posVel: 0.0
    property real posTarget: minCenterX
    property bool posSpringing: false

    property real rubberBandOffset: 0.0
    property real rubberBandVel: 0.0
    property bool rubberBandSpringing: false
    property real dragStartX: 0.0
    property real dragStartCenterX: 0.0
    property double touchBeganTime: 0.0

    property real morph: 0.0
    property real morphVel: 0.0
    property real morphTarget: 0.0
    property real morphResponse: 0.4
    property real morphDamping: 0.6
    property bool morphSpringing: false

    Component.onCompleted: {
        thumbCenterX = targetCenterX
        posTarget = targetCenterX
    }

    onWidthChanged: {
        if (!dragging && !posSpringing) {
            thumbCenterX = targetCenterX
            posTarget = targetCenterX
        }
    }

    onValueChanged: {
        if (!dragging && !posSpringing) {
            thumbCenterX = targetCenterX
            posTarget = targetCenterX
        }
    }

    function expandThumb() {
        if (!liquidGlass) return
        morphTarget = 1.0
        morphResponse = 0.4
        morphDamping = 0.6
        morphSpringing = true
    }

    function contractThumb() {
        morphTarget = 0.0
        morphResponse = 0.6
        morphDamping = 0.7
        morphSpringing = true
    }

    function cancelDrag() {
        if (!dragging && morphTarget <= 0.0 && Math.abs(rubberBandOffset) <= 0.05)
            return
        dragging = false
        contractThumb()
        posTarget = targetCenterX
        posSpringing = true
        if (Math.abs(rubberBandOffset) > 0.05) {
            rubberBandVel = 0.0
            rubberBandSpringing = true
        } else {
            rubberBandOffset = 0.0
        }
    }

    onVisibleChanged: if (!visible) cancelDrag()
    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (root.Window.window && !root.Window.window.active)
                root.cancelDrag()
        }
    }

    // Rubber-band track geometry (matching slider.js updateTrackLayout + updateTrackFill)
    readonly property real trackOffsetX: rubberBandOffset * 0.75 - Math.abs(rubberBandOffset) * 0.25
    readonly property real effectiveTrackH: Math.max(2.0, trackHeight - Math.abs(rubberBandOffset) / 3.0)
    readonly property real effectiveTrackW: width + Math.abs(rubberBandOffset) * 0.5
    readonly property real kMin: Math.max(0, Math.min(1, (thumbCenterX - minCenterX) / 10.0))
    readonly property real kMax: Math.max(0, Math.min(1, (maxCenterX - thumbCenterX) / 10.0))
    readonly property real fillW: Math.max(0, thumbCenterX - trackOffsetX) * kMin * kMax
                                + effectiveTrackW * (1.0 - kMax)

    function clampWithRubberBand(cx) {
        return Springs.clampWithRubberBand(cx, minCenterX, maxCenterX)
    }

    // Spring solver using shared UIKIT_FREQUENCIES (ThumbMorph, position settle, rubber-band).
    FrameAnimation {
        running: root.rubberBandSpringing || root.morphSpringing || root.posSpringing
        onTriggered: {
            if (root.morphSpringing) {
                const r = Springs.stepUikitSpring(
                    root.morph, root.morphVel, root.morphTarget,
                    root.morphResponse, root.morphDamping, frameTime, 0.002, 0.01)
                root.morph = r.value
                root.morphVel = r.velocity
                if (r.settled) root.morphSpringing = false
            }
            if (root.posSpringing) {
                const r = Springs.stepUikitSpring(
                    root.thumbCenterX, root.posVel, root.posTarget,
                    0.5, 1.0, frameTime, 0.1, 1.0)
                root.thumbCenterX = r.value
                root.posVel = r.velocity
                if (r.settled) root.posSpringing = false
            }
            if (root.rubberBandSpringing) {
                const r = Springs.stepUikitSpring(
                    root.rubberBandOffset, root.rubberBandVel, 0.0,
                    0.3, 0.8, frameTime, 0.05, 0.5)
                root.rubberBandOffset = r.value
                root.rubberBandVel = r.velocity
                if (r.settled) root.rubberBandSpringing = false
            }
            glassThumb.syncSourceRect()
        }
    }

    Timer {
        id: tapContractTimer
        interval: 200
        onTriggered: {
            if (!root.dragging)
                root.contractThumb()
        }
    }

    // Visible track & active fill on screen (clean, never clips or paints a capture box)
    Rectangle {
        x: root.trackOffsetX
        y: (root.height - root.effectiveTrackH) * 0.5
        width: root.effectiveTrackW
        height: root.effectiveTrackH
        radius: height * 0.5
        color: root.maximumTrackColor
        antialiasing: true
    }

    Rectangle {
        x: root.trackOffsetX
        y: (root.height - root.effectiveTrackH) * 0.5
        width: Math.max(0, Math.min(root.effectiveTrackW, root.fillW))
        height: root.effectiveTrackH
        radius: height * 0.5
        color: root.minimumTrackColor
        antialiasing: true
    }

    // Offscreen capture scene (backdrop + track + fill) hidden via hideSource: true
    // Padding scales with the expanded thumb so larger sheet sliders never clip.
    Item {
        id: trackCaptureScene
        readonly property real padX: Math.max(16, Math.ceil(root.expandedWidth * 0.5 + 10))
        readonly property real padY: Math.max(7, Math.ceil((root.expandedHeight - root.height) * 0.5 + 10))
        x: -padX
        y: -padY
        width: root.width + padX * 2
        height: root.height + padY * 2

        Rectangle {
            anchors.fill: parent
            visible: root.backdropSource === null
            color: root.cardBgColor
        }

        ShaderEffectSource {
            id: bgSlice
            anchors.fill: parent
            visible: root.backdropSource !== null
            sourceItem: root.backdropSource
            property real gx: 0
            property real gy: 0
            sourceRect: Qt.rect(gx, gy, width, height)
            live: glassHost.visible
            smooth: true

            function sync() {
                if (!root.backdropSource) return
                const p = trackCaptureScene.mapToItem(root.backdropSource, 0, 0)
                if (isFinite(p.x) && isFinite(p.y)) {
                    gx = p.x
                    gy = p.y
                }
            }
            Component.onCompleted: sync()
        }

        Rectangle {
            x: trackCaptureScene.padX + root.trackOffsetX
            y: trackCaptureScene.padY + (root.height - root.effectiveTrackH) * 0.5
            width: root.effectiveTrackW
            height: root.effectiveTrackH
            radius: height * 0.5
            color: root.maximumTrackColor
            antialiasing: true
        }

        Rectangle {
            x: trackCaptureScene.padX + root.trackOffsetX
            y: trackCaptureScene.padY + (root.height - root.effectiveTrackH) * 0.5
            width: Math.max(0, Math.min(root.effectiveTrackW, root.fillW))
            height: root.effectiveTrackH
            radius: height * 0.5
            color: root.minimumTrackColor
            antialiasing: true
        }
    }

    ShaderEffectSource {
        id: hiddenTrackHost
        x: trackCaptureScene.x
        y: trackCaptureScene.y
        width: trackCaptureScene.width
        height: trackCaptureScene.height
        sourceItem: trackCaptureScene
        hideSource: true
        visible: false
        live: glassHost.visible
    }

    // Contracted resting white pill thumb (scales up and fades out as morph -> 1, matching thumb.js)
    Item {
        id: contractedHost
        x: root.thumbCenterX - width * 0.5
        anchors.verticalCenter: parent.verticalCenter
        width: root.contractedWidth
        height: root.contractedHeight
        visible: root.morph < 0.99
        opacity: root.liquidGlass ? Math.max(0.0, Math.min(1.0, 1.0 - root.morph)) : 1.0

        readonly property real sx: 1.0 + (root.expandedWidth / root.contractedWidth - 1.0) * root.morph
        readonly property real sy: 1.0 + (root.expandedHeight / root.contractedHeight - 1.0) * root.morph

        transform: Scale {
            origin.x: contractedHost.width * 0.5
            origin.y: contractedHost.height * 0.5
            xScale: root.liquidGlass ? contractedHost.sx : 1.0
            yScale: root.liquidGlass ? contractedHost.sy : 1.0
        }

        SoftShadow {
            anchors.fill: parent
            offsetY: 1.5
            radius: parent.height * 0.5
            blur: 6
            spread: 0
            color: "#33000000"
        }

        Rectangle {
            anchors.fill: parent
            radius: height * 0.5
            color: root.thumbColor
            antialiasing: true
        }
    }

    // Expanded refractive Liquid Glass lens (fixed expanded raster, scaled by morph)
    Item {
        id: glassHost
        x: root.thumbCenterX - width * 0.5
        anchors.verticalCenter: parent.verticalCenter
        width: root.expandedWidth
        height: root.expandedHeight
        visible: root.liquidGlass && root.morph > 0.005
        opacity: Math.max(0.0, Math.min(1.0, root.morph))

        readonly property real sx: 1.0 + (root.contractedWidth / root.expandedWidth - 1.0) * (1.0 - root.morph)
        readonly property real sy: 1.0 + (root.contractedHeight / root.expandedHeight - 1.0) * (1.0 - root.morph)

        transform: Scale {
            origin.x: glassHost.width * 0.5
            origin.y: glassHost.height * 0.5
            xScale: glassHost.sx
            yScale: glassHost.sy
        }

        onXChanged: glassThumb.syncSourceRect()

        SoftShadow {
            anchors.fill: parent
            offsetY: 4
            radius: parent.height * 0.5
            blur: 14
            spread: 0
            color: "#38000000"
        }

        LiquidGlassView {
            id: glassThumb
            anchors.fill: parent
            backdropSource: hiddenTrackHost
            material: "thumb"
            dark: root.dark
            cornerRadius: height * 0.5
            capturePad: 8
            magnification: 1.3
            fixedTextureWidth: root.expandedWidth + 16
            fixedTextureHeight: root.expandedHeight + 16
            liveCapture: glassHost.visible
        }
    }

    MouseArea {
        id: sliderMouse
        anchors.fill: parent
        anchors.margins: -6
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        preventStealing: root.dragging

        readonly property bool isAndroid: Qt.platform.os === "android"
        property real dragStartY: 0.0
        property bool verticalRejected: false

        onPressed: function (mouse) {
            const lx = mouse.x - 6
            const ly = mouse.y - 6
            // On Android, only activate when grabbing the white thumb pill so
            // dragging anywhere else on the row scrolls the sheet cleanly.
            if (isAndroid) {
                const halfW = root.contractedWidth * 0.5 + 12
                if (Math.abs(lx - root.thumbCenterX) > halfW) {
                    mouse.accepted = false
                    return
                }
            }
            verticalRejected = false
            tapContractTimer.stop()
            root.posSpringing = false
            root.rubberBandSpringing = false
            root.rubberBandOffset = 0.0
            root.rubberBandVel = 0.0
            root.dragging = false
            root.touchBeganTime = Date.now()
            root.dragStartX = lx
            dragStartY = ly
            root.dragStartCenterX = root.thumbCenterX
            bgSlice.sync()
            root.expandThumb()
            glassThumb.syncSourceRect()
        }

        onPositionChanged: function (mouse) {
            if (!pressed || verticalRejected) return
            const lx = mouse.x - 6
            const ly = mouse.y - 6
            const translation = lx - root.dragStartX
            const dy = ly - dragStartY
            if (!root.dragging) {
                if (Math.abs(dy) > 8 && Math.abs(dy) > Math.abs(translation) * 1.2) {
                    verticalRejected = true
                    root.contractThumb()
                    return
                }
                if (Math.abs(translation) > 4 && Math.abs(translation) >= Math.abs(dy))
                    root.dragging = true
                else
                    return
            }

            const rawCenter = root.dragStartCenterX + translation
            const clampedRB = root.clampWithRubberBand(rawCenter)
            if (rawCenter < root.minCenterX)
                root.rubberBandOffset = clampedRB - root.minCenterX
            else if (rawCenter > root.maxCenterX)
                root.rubberBandOffset = clampedRB - root.maxCenterX
            else
                root.rubberBandOffset = 0.0

            root.thumbCenterX = clampedRB
            const effCenter = Math.max(root.minCenterX, Math.min(root.maxCenterX, rawCenter))
            const next = root.centerRange > 0 ? (effCenter - root.minCenterX) / root.centerRange : 0.0
            root.moved(next)
            glassThumb.syncSourceRect()
        }

        onReleased: function (mouse) {
            if (verticalRejected) {
                verticalRejected = false
                root.dragging = false
                root.contractThumb()
                return
            }
            const elapsed = Date.now() - root.touchBeganTime
            if (!isAndroid && elapsed < 150 && !root.dragging) {
                const lx = mouse.x - 6
                const clamped = Math.max(root.minCenterX, Math.min(root.maxCenterX, lx))
                const next = root.centerRange > 0 ? (clamped - root.minCenterX) / root.centerRange : 0.0
                root.moved(next)
                root.posTarget = clamped
                root.posSpringing = true
                tapContractTimer.restart()
                return
            }
            root.dragging = false
            root.contractThumb()
            root.posTarget = root.targetCenterX
            root.posSpringing = true
            if (Math.abs(root.rubberBandOffset) > 0.05) {
                root.rubberBandVel = 0.0
                root.rubberBandSpringing = true
            } else {
                root.rubberBandOffset = 0.0
            }
        }

        onCanceled: {
            verticalRejected = false
            root.dragging = false
            root.contractThumb()
            root.posTarget = root.targetCenterX
            root.posSpringing = true
            if (Math.abs(root.rubberBandOffset) > 0.05)
                root.rubberBandSpringing = true
        }

        onWheel: function (wheel) {
            if (!root.wheelEnabled) {
                wheel.accepted = false
                return
            }
            const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05
            root.moved(Math.max(0, Math.min(1, root.value + step)))
        }
    }
}
