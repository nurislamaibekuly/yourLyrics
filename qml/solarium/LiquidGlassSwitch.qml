pragma ComponentBehavior: Bound

import QtQuick
import YourLyrics 1.0

Item {
    id: root

    property bool checked: false
    property bool liquidGlass: true
    property bool dark: true
    property color cardBgColor: dark ? "#2c2c2e" : "#ffffff"
    property Item backdropSource: null

    signal toggled(bool value)

    implicitWidth: liquidGlass ? 64 : 51
    implicitHeight: liquidGlass ? 28 : 31
    width: implicitWidth
    height: implicitHeight

    property real fraction: checked ? 1.0 : 0.0
    onCheckedChanged: {
        if (!swMouse.dragging)
            fraction = checked ? 1.0 : 0.0
    }

    Spring { id: v; damping: 1.0; stiffness: 1000; Component.onCompleted: snap(root.fraction) }
    onFractionChanged: v.target = fraction

    readonly property bool active: root.liquidGlass && (swMouse.held || Math.abs(v.value - v.target) > 0.025)
    Spring { id: p; damping: 1.0; stiffness: 1000; target: root.active ? 1.0 : 0.0 }
    Spring { id: sx; damping: 0.6; stiffness: 250; Component.onCompleted: snap(1.0); target: root.active ? 1.5 : 1.0 }
    Spring { id: sy; damping: 0.7; stiffness: 250; Component.onCompleted: snap(1.0); target: root.active ? 1.5 : 1.0 }
    Spring { id: vel; damping: 0.5; stiffness: 300; target: v.velocity }

    readonly property bool animating: swMouse.held || v.running || p.running || sx.running || sy.running || vel.running
    readonly property real thumbW: liquidGlass ? 40 : 27
    readonly property real thumbH: liquidGlass ? 24 : 27
    readonly property real travel: Math.max(1, width - 4 - thumbW)

    Rectangle {
        id: track
        anchors.fill: parent
        radius: height * 0.5
        readonly property color offColor: root.dark ? "#5c787880" : "#33787878"
        readonly property color onColor: root.dark ? "#30d158" : "#34c759"
        readonly property real f: Math.max(0, Math.min(1, v.value))
        color: Qt.rgba(
            offColor.r + (onColor.r - offColor.r) * f,
            offColor.g + (onColor.g - offColor.g) * f,
            offColor.b + (onColor.b - offColor.b) * f,
            offColor.a + (onColor.a - offColor.a) * f
        )
        antialiasing: true
    }

    Item {
        id: fallbackBackdrop
        x: -24; y: -24
        width: root.width + 48
        height: root.height + 48
        visible: false
        Rectangle {
            anchors.fill: parent
            color: root.cardBgColor
        }
    }

    Item {
        id: thumb
        x: 2 + root.travel * Math.max(0, Math.min(1, v.value))
        y: (root.height - height) * 0.5
        width: root.thumbW
        height: root.thumbH

        readonly property real s: vel.value / 50.0
        readonly property real curScaleX: root.liquidGlass
            ? (sx.value / (1.0 - Math.max(-0.2, Math.min(0.2, s * 0.75))))
            : 1.0
        readonly property real curScaleY: root.liquidGlass
            ? (sy.value * (1.0 - Math.max(-0.2, Math.min(0.2, s * 0.25))))
            : 1.0

        transform: Scale {
            origin.x: thumb.width * 0.5
            origin.y: thumb.height * 0.5
            xScale: thumb.curScaleX
            yScale: thumb.curScaleY
        }

        SoftShadow {
            anchors.fill: parent
            offsetY: 1.5
            radius: parent.height * 0.5
            blur: 4
            color: "#14000000"
        }

        Rectangle {
            anchors.fill: parent
            visible: !root.liquidGlass
            radius: height * 0.5
            color: "#ffffff"
            antialiasing: true
        }

        LiquidGlassView {
            id: glass
            anchors.fill: parent
            visible: root.liquidGlass
            backdropSource: root.backdropSource ? root.backdropSource : fallbackBackdrop
            backdropColor: root.backdropSource ? "transparent" : root.cardBgColor
            material: "thumb"
            dark: root.dark
            cornerRadius: height * 0.5
            capturePad: 12
            magnification: 1.0
            liveCapture: root.animating || p.value > 0.005

            extraItem: track
            extraLive: root.animating
            readonly property real kx: (2.0 / 3.0 + (0.75 - 2.0 / 3.0) * p.value) / Math.max(0.01, thumb.curScaleX)
            readonly property real ky: Math.max(0.001, 0.75 * p.value) / Math.max(0.01, thumb.curScaleY)
            extraRect: Qt.rect(
                thumb.width * 0.5 + (track.x - (thumb.x + thumb.width * 0.5)) * kx,
                thumb.height * 0.5 + (track.y - (thumb.y + thumb.height * 0.5)) * ky,
                track.width * kx,
                track.height * ky
            )

            blurOverride: 8.0 * (1.0 - p.value)
            refHOverride: 5.0 * p.value
            refAOverride: 10.0 * p.value
            chroma: true
            saturationOverride: 1.0
            surfaceColor: Qt.rgba(1, 1, 1, 1.0 - p.value)
            ambientHighlight: true
            highlightAlpha: p.value
            highlightWidth: 0.5 / 1.5
            innerShadowAlpha: p.value
            innerShadowRadius: 4.0 * p.value
        }
    }

    MouseArea {
        id: swMouse
        anchors.fill: parent
        anchors.margins: -8
        preventStealing: dragging
        cursorShape: Qt.PointingHandCursor

        property bool held: false
        property bool dragging: false
        property bool verticalRejected: false
        property real startX: 0
        property real startY: 0
        property real lastX: 0

        onPressed: function (ev) {
            held = true
            dragging = false
            verticalRejected = false
            startX = ev.x
            startY = ev.y
            lastX = ev.x
            glass.syncSourceRect()
        }

        onPositionChanged: function (ev) {
            if (!pressed || verticalRejected) return
            const dxTotal = ev.x - startX
            const dyTotal = ev.y - startY
            if (!dragging) {
                if (Math.abs(dyTotal) > 8 && Math.abs(dyTotal) > Math.abs(dxTotal) * 1.2) {
                    verticalRejected = true
                    held = false
                    return
                }
                if (Math.abs(dxTotal) > 3 && Math.abs(dxTotal) >= Math.abs(dyTotal)) {
                    dragging = true
                    lastX = ev.x
                }
                return
            }
            const step = (ev.x - lastX) / root.travel
            if (step !== 0) {
                root.fraction = Math.max(0, Math.min(1, root.fraction + step))
                lastX = ev.x
            }
        }

        onReleased: {
            if (verticalRejected) {
                verticalRejected = false
                held = false
                dragging = false
                root.fraction = root.checked ? 1.0 : 0.0
                return
            }
            const next = dragging ? (root.fraction >= 0.5) : !root.checked
            held = false
            dragging = false
            root.fraction = next ? 1.0 : 0.0
            if (next !== root.checked)
                root.toggled(next)
        }

        onCanceled: {
            verticalRejected = false
            held = false
            dragging = false
            root.fraction = root.checked ? 1.0 : 0.0
        }
    }
}
