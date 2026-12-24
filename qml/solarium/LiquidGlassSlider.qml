pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import YourLyrics 1.0

Item {
    id: root

    property real value: 0.85
    property Item backdropSource: null
    property bool liquidGlass: true
    property bool dark: true
    property real trackHeight: 6
    property real contractedWidth: 40
    property real contractedHeight: 24
    property real expandedWidth: 60
    property real expandedHeight: 36
    property color minimumTrackColor: dark ? "#0091ff" : "#0088ff"
    property color maximumTrackColor: dark ? "#5c787880" : "#33787878"
    property color thumbColor: "#ffffff"
    property color cardBgColor: "transparent"
    property bool wheelEnabled: true

    signal moved(real fraction)

    implicitWidth: 102
    implicitHeight: Math.max(24, contractedHeight)

    readonly property real clampedValue: Math.max(0, Math.min(1, value))
    property real fraction: clampedValue
    onClampedValueChanged: {
        if (!sliderMouse.dragging)
            fraction = clampedValue
    }

    Spring { id: v; damping: 1.0; stiffness: 1000; Component.onCompleted: snap(root.fraction) }
    onFractionChanged: v.target = fraction

    readonly property bool active: root.liquidGlass && (sliderMouse.held || Math.abs(v.value - v.target) > 0.025)
    Spring { id: p; damping: 1.0; stiffness: 1000; target: root.active ? 1.0 : 0.0 }
    readonly property real targetScaleX: contractedWidth > 0 ? Math.max(1.35, expandedWidth / contractedWidth) : 1.5
    readonly property real targetScaleY: contractedHeight > 0 ? Math.max(1.35, expandedHeight / contractedHeight) : 1.5
    Spring { id: sx; damping: 0.6; stiffness: 250; Component.onCompleted: snap(1.0); target: root.active ? root.targetScaleX : 1.0 }
    Spring { id: sy; damping: 0.7; stiffness: 250; Component.onCompleted: snap(1.0); target: root.active ? root.targetScaleY : 1.0 }
    Spring { id: vel; damping: 0.5; stiffness: 300; target: v.velocity }

    readonly property bool animating: sliderMouse.held || v.running || p.running || sx.running || sy.running || vel.running

    function cancelDrag() {
        sliderMouse.held = false
        sliderMouse.dragging = false
        sliderMouse.verticalRejected = false
        root.fraction = root.clampedValue
    }

    onVisibleChanged: if (!visible) cancelDrag()
    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (root.Window.window && !root.Window.window.active)
                root.cancelDrag()
        }
    }

    Rectangle {
        id: track
        y: (root.height - height) * 0.5
        width: root.width
        height: root.trackHeight
        radius: height * 0.5
        color: root.maximumTrackColor
        antialiasing: true

        Rectangle {
            width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, Math.min(1, v.value))))
            height: parent.height
            radius: height * 0.5
            color: root.minimumTrackColor
            antialiasing: true
        }
    }

    Item {
        id: fallbackBackdrop
        x: -24; y: -24
        width: root.width + 48
        height: root.height + 48
        visible: false
        Rectangle {
            anchors.fill: parent
            color: root.cardBgColor.a > 0.001 ? root.cardBgColor : (root.dark ? "#1c1c1e" : "#f2f2f7")
        }
    }

    Item {
        id: thumb
        width: root.contractedWidth
        height: root.contractedHeight
        x: Math.max(-width * 0.25, Math.min(root.width - width * 0.75, root.width * Math.max(0, Math.min(1, v.value)) - width * 0.5))
        y: (root.height - height) * 0.5

        readonly property real s: vel.value / 10.0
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
            color: root.thumbColor
            antialiasing: true
        }

        LiquidGlassView {
            id: glass
            anchors.fill: parent
            visible: root.liquidGlass
            backdropSource: root.backdropSource ? root.backdropSource : fallbackBackdrop
            backdropColor: root.backdropSource ? "transparent" : (root.cardBgColor.a > 0.001 ? root.cardBgColor : (root.dark ? "#1c1c1e" : "#f2f2f7"))
            material: "thumb"
            dark: root.dark
            cornerRadius: height * 0.5
            capturePad: 12
            magnification: 1.0
            liveCapture: root.animating || p.value > 0.005

            extraItem: track
            extraLive: root.animating
            readonly property real kx: (2.0 / 3.0 + (1.0 - 2.0 / 3.0) * p.value) / Math.max(0.01, thumb.curScaleX)
            readonly property real ky: Math.max(0.001, p.value) / Math.max(0.01, thumb.curScaleY)
            extraRect: Qt.rect(
                thumb.width * 0.5 + (track.x - (thumb.x + thumb.width * 0.5)) * kx,
                thumb.height * 0.5 + (track.y - (thumb.y + thumb.height * 0.5)) * ky,
                track.width * kx,
                track.height * ky
            )

            blurOverride: 8.0 * (1.0 - p.value)
            refHOverride: 10.0 * p.value
            refAOverride: 14.0 * p.value
            chroma: true
            saturationOverride: 1.0
            surfaceColor: Qt.rgba(root.thumbColor.r, root.thumbColor.g, root.thumbColor.b, 1.0 - p.value)
            ambientHighlight: true
            highlightAlpha: p.value
            highlightWidth: 0.5 / 1.5
            innerShadowAlpha: p.value
            innerShadowRadius: 4.0 * p.value
        }
    }

    MouseArea {
        id: sliderMouse
        anchors.fill: parent
        anchors.margins: -8
        hoverEnabled: true
        preventStealing: dragging
        cursorShape: Qt.PointingHandCursor

        property bool held: false
        property bool dragging: false
        property bool verticalRejected: false
        property real startX: 0
        property real startY: 0
        property real lastX: 0

        onPressed: function (mouse) {
            const lx = mouse.x - 8
            held = true
            dragging = false
            verticalRejected = false
            startX = lx
            startY = mouse.y - 8
            lastX = lx
            glass.syncSourceRect()
        }

        onPositionChanged: function (mouse) {
            if (!pressed || verticalRejected) return
            const lx = mouse.x - 8
            const ly = mouse.y - 8
            const dxTotal = lx - startX
            const dyTotal = ly - startY
            if (!dragging) {
                if (Math.abs(dyTotal) > 8 && Math.abs(dyTotal) > Math.abs(dxTotal) * 1.2) {
                    verticalRejected = true
                    held = false
                    return
                }
                if (Math.abs(dxTotal) > 3 && Math.abs(dxTotal) >= Math.abs(dyTotal)) {
                    dragging = true
                    const next = Math.max(0, Math.min(1, lx / Math.max(1, root.width)))
                    lastX = lx
                    root.fraction = next
                    root.moved(next)
                }
                return
            }
            const next = Math.max(0, Math.min(1, root.fraction + (lx - lastX) / Math.max(1, root.width)))
            lastX = lx
            root.fraction = next
            root.moved(next)
        }

        onReleased: function (mouse) {
            if (verticalRejected) {
                verticalRejected = false
                held = false
                dragging = false
                return
            }
            if (!dragging) {
                const lx = mouse.x - 8
                const next = Math.max(0, Math.min(1, lx / Math.max(1, root.width)))
                root.fraction = next
                root.moved(next)
            }
            held = false
            dragging = false
        }

        onCanceled: root.cancelDrag()

        onWheel: function (wheel) {
            if (!root.wheelEnabled) {
                wheel.accepted = false
                return
            }
            const next = Math.max(0, Math.min(1, root.fraction + (wheel.angleDelta.y > 0 ? 0.05 : -0.05)))
            root.fraction = next
            root.moved(next)
        }
    }
}
