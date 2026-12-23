pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "SolariumSprings.js" as Springs

// Qt 6 QML port of src/renderer/solarium/switch.js + thumb.js:
// 63x28 iOS 26 Liquid Glass toggle switch with hold-and-drag, rubber-band
// clamping past ends, live edge-toggle, bouncy ThumbMorph spring (expand
// 0.4s/0.6, contract 0.6s/0.7) overflowing to 58x38.333 refractive glass
// lens (magnification 0.75) sampling the switch's own track + card surface.
Item {
    id: root

    property bool checked: false
    property bool liquidGlass: true
    property bool dark: true
    property color cardBgColor: dark ? "#2c2c2e" : "#ffffff"
    property Item backdropSource: null

    signal toggled(bool value)

    implicitWidth: liquidGlass ? 63 : 51
    implicitHeight: liquidGlass ? 28 : 31
    width: implicitWidth
    height: implicitHeight

    readonly property real pad: 2
    readonly property real contractedW: liquidGlass ? 37 : 27
    readonly property real contractedH: liquidGlass ? 24 : 27
    readonly property real expandedW: 58
    readonly property real expandedH: 38.333
    readonly property real minCenterX: pad + contractedW * 0.5
    readonly property real maxCenterX: Math.max(minCenterX, width - minCenterX)
    readonly property real targetCenterX: checked ? maxCenterX : minCenterX

    // Thumb position & morph spring state (matching switch.js + thumb.js)
    property real thumbCenterX: minCenterX
    property real posVel: 0.0
    property real posTarget: minCenterX
    property bool posSpringing: false

    property real morph: 0.0
    property real morphVel: 0.0
    property real morphTarget: 0.0
    property real morphResponse: 0.4
    property real morphDamping: 0.6
    property bool morphSpringing: false

    // Drag gesture state
    property bool dragging: false
    property bool didToggleDuringDrag: false
    property bool wasCheckedAtStart: false
    property real dragStartX: 0.0
    property real dragStartCenterX: 0.0
    property double touchBeganTime: 0.0

    Component.onCompleted: {
        thumbCenterX = targetCenterX
        posTarget = targetCenterX
    }

    // The thumb's resting places move with the size, which Liquid Glass changes.
    function settleThumb() {
        if (dragging)
            return
        posSpringing = false
        thumbCenterX = checked ? maxCenterX : minCenterX
        posTarget = thumbCenterX
    }
    onMinCenterXChanged: settleThumb()
    onMaxCenterXChanged: settleThumb()

    onCheckedChanged: {
        if (!dragging) {
            // targetCenterX may not have followed `checked` yet.
            posTarget = checked ? maxCenterX : minCenterX
            posSpringing = true
        }
    }

    function clampWithRubberBand(cx) {
        return Springs.clampWithRubberBand(cx, minCenterX, maxCenterX)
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

    Timer {
        id: tapContractTimer
        interval: 200
        onTriggered: {
            if (!root.dragging)
                root.contractThumb()
        }
    }

    // Damped spring solver using shared UIKIT_FREQUENCIES (ThumbMorph & position)
    FrameAnimation {
        running: root.morphSpringing || root.posSpringing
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
            glassThumb.syncSourceRect()
        }
    }

    // Visible pill track on screen (no rectangular background box)
    Rectangle {
        id: visibleTrack
        anchors.fill: parent
        radius: height * 0.5
        color: root.checked ? "#34c759" : "#3d767680"
        antialiasing: true
        Behavior on color { ColorAnimation { duration: 250 } }
    }

    // Offscreen capture scene (card bg + track pill) hidden from screen via hideSource: true
    Item {
        id: switchTrackScene
        x: -24
        y: -16
        width: root.width + 48
        height: root.height + 32

        Rectangle {
            anchors.fill: parent
            color: root.cardBgColor
        }

        Rectangle {
            x: 24
            y: 16
            width: root.width
            height: root.height
            radius: height * 0.5
            color: visibleTrack.color
            antialiasing: true
        }
    }

    ShaderEffectSource {
        id: hiddenTrackHost
        x: switchTrackScene.x
        y: switchTrackScene.y
        width: switchTrackScene.width
        height: switchTrackScene.height
        sourceItem: switchTrackScene
        hideSource: true
        visible: false
        live: glassHost.visible
    }

    // Contracted solid white pill thumb (scales up and fades out as morph -> 1)
    Item {
        id: contractedHost
        x: root.thumbCenterX - width * 0.5
        anchors.verticalCenter: parent.verticalCenter
        width: root.contractedW
        height: root.contractedH
        visible: root.morph < 0.99
        opacity: Math.max(0.0, Math.min(1.0, 1.0 - root.morph))

        readonly property real sx: 1.0 + (root.expandedW / root.contractedW - 1.0) * root.morph
        readonly property real sy: 1.0 + (root.expandedH / root.contractedH - 1.0) * root.morph

        transform: Scale {
            origin.x: contractedHost.width * 0.5
            origin.y: contractedHost.height * 0.5
            xScale: root.liquidGlass ? contractedHost.sx : 1.0
            yScale: root.liquidGlass ? contractedHost.sy : 1.0
        }

        SoftShadow {
            anchors.fill: parent
            offsetY: 2
            radius: parent.height * 0.5
            blur: 6
            spread: 0
            color: "#33000000"
        }

        Rectangle {
            anchors.fill: parent
            radius: height * 0.5
            color: "#ffffff"
            antialiasing: true
        }
    }

    // Expanded refractive Liquid Glass thumb (fixed 58x38.333 raster, scaled by morph)
    Item {
        id: glassHost
        x: root.thumbCenterX - width * 0.5
        anchors.verticalCenter: parent.verticalCenter
        width: root.expandedW
        height: root.expandedH
        visible: root.liquidGlass && root.morph > 0.005
        opacity: Math.max(0.0, Math.min(1.0, root.morph))

        readonly property real sx: 1.0 + (root.contractedW / root.expandedW - 1.0) * (1.0 - root.morph)
        readonly property real sy: 1.0 + (root.contractedH / root.expandedH - 1.0) * (1.0 - root.morph)

        transform: Scale {
            origin.x: glassHost.width * 0.5
            origin.y: glassHost.height * 0.5
            xScale: glassHost.sx
            yScale: glassHost.sy
        }

        onXChanged: glassThumb.syncSourceRect()

        SoftShadow {
            anchors.fill: parent
            offsetY: 5
            radius: parent.height * 0.5
            blur: 14
            spread: 0
            color: "#33000000"
        }

        LiquidGlassView {
            id: glassThumb
            anchors.fill: parent
            backdropSource: hiddenTrackHost
            material: "thumb"
            dark: root.dark
            cornerRadius: height * 0.5
            capturePad: 8
            magnification: 0.75
            fixedTextureWidth: root.expandedW + 16
            fixedTextureHeight: root.expandedH + 16
            liveCapture: glassHost.visible
        }
    }

    MouseArea {
        id: swMouse
        anchors.fill: parent
        anchors.margins: -6
        cursorShape: Qt.ArrowCursor
        preventStealing: root.dragging

        property real dragStartY: 0.0
        property bool verticalRejected: false

        onPressed: function (ev) {
            verticalRejected = false
            tapContractTimer.stop()
            root.posSpringing = false
            root.dragging = false
            root.wasCheckedAtStart = root.checked
            root.didToggleDuringDrag = false
            root.touchBeganTime = Date.now()
            root.dragStartX = ev.x - 6
            dragStartY = ev.y - 6
            root.dragStartCenterX = root.thumbCenterX
            root.expandThumb()
            glassThumb.syncSourceRect()
            console.log("[switch] pressed checked=" + root.checked)
        }

        onPositionChanged: function (ev) {
            if (!pressed || verticalRejected) return
            const lx = ev.x - 6
            const ly = ev.y - 6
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
            const clamped = root.clampWithRubberBand(rawCenter)
            root.thumbCenterX = clamped
            glassThumb.syncSourceRect()

            // Live edge-toggle when reaching within 5px of opposite end (switch.js)
            const hitLeft = clamped <= root.minCenterX + 5 && root.checked
            const hitRight = clamped >= root.maxCenterX - 5 && !root.checked
            if (hitLeft || hitRight) {
                root.didToggleDuringDrag = true
                root.toggled(hitRight)
            }
        }

        onReleased: {
            if (verticalRejected) {
                verticalRejected = false
                root.dragging = false
                root.contractThumb()
                root.posTarget = root.targetCenterX
                root.posSpringing = true
                return
            }
            const elapsed = Date.now() - root.touchBeganTime
            if (elapsed < 150 && !root.dragging) {
                console.log("[switch] tap toggle -> " + !root.checked)
                root.toggled(!root.checked)
                root.posTarget = root.targetCenterX
                root.posSpringing = true
                tapContractTimer.restart()
                return
            }
            if (!root.didToggleDuringDrag) {
                console.log("[switch] drag release toggle -> " + !root.checked)
                root.toggled(!root.checked)
            } else {
                console.log("[switch] drag release (already toggled) checked=" + root.checked)
            }
            root.dragging = false
            root.contractThumb()
            root.posTarget = root.targetCenterX
            root.posSpringing = true
        }

        onCanceled: {
            verticalRejected = false
            root.dragging = false
            root.contractThumb()
            root.posTarget = root.targetCenterX
            root.posSpringing = true
        }
    }
}
