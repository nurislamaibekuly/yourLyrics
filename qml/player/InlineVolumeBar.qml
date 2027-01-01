pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

// Inline volume bar:
// - Portrait (elastic): ElasticSlider track, relative drag with overdrag stretch;
//   the speaker icons ride the slider's ends.
// - Elsewhere: frosted pill (600ms progressExpand).
// - Both: 4-wave staggered speaker bounce (0/50/100/150ms).
Item {
    id: root

    required property var theme
    property real value: 0.75
    property real visualHeight: 6
    property real iconSize: 36
    property bool wide: false

    signal volumeChanged(real fraction)

    readonly property bool isAndroid: Qt.platform.os === "android"
    // Portrait only: elastic capsule slider with speaker icons riding its ends
    property bool elastic: false
    readonly property bool dragging: elastic ? volumeSlider.isActive : mouse.pressed
    property real dragFraction: value
    property real lastVolumeFraction: value

    height: Math.max(40, iconSize)

    function clamp01(v) { return Math.max(0, Math.min(1, v)) }

    function triggerMinBounce() {
        minBounce.restart()
    }

    function triggerMaxBounce() {
        wave1Bounce.restart()
        wave2Bounce.restart()
        wave3Bounce.restart()
        wave4Bounce.restart()
    }

    function commitFraction(f, fromPointerDown) {
        if (f <= 0.0005 && (lastVolumeFraction > 0.0005 || fromPointerDown))
            triggerMinBounce()
        else if (f >= 0.9995 && (lastVolumeFraction < 0.9995 || fromPointerDown))
            triggerMaxBounce()
        lastVolumeFraction = f
        dragFraction = f
        root.volumeChanged(f)
    }

    // Left min speaker icon (single body path, shifts outward with ElasticSlider on Android)
    Image {
        id: minIcon
        x: (root.elastic ? -0.087 : -7 / 36) * root.iconSize + (root.elastic ? volumeSlider.leadingLabelShift : 0)
        anchors.verticalCenter: parent.verticalCenter
        height: root.iconSize
        width: height * (32.0 / 40.0)
        source: "qrc:/icons/volume-min.svg"
        fillMode: Image.PreserveAspectFit
        smooth: true
        opacity: (root.elastic && root.dragging) ? 1.0 : (root.wide || root.elastic ? 0.45 : 0.55)
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        transformOrigin: Item.Center
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }

        SequentialAnimation {
            id: minBounce
            NumberAnimation { target: minIcon; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
            NumberAnimation { target: minIcon; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
            NumberAnimation { target: minIcon; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
        }
    }

    // Right max speaker icon: 4 separate staggered wave layers
    // (delays: 0ms, 50ms, 100ms, 150ms; 1.0 -> 1.2 -> 0.85 -> 1.0 at 200ms per step)
    Item {
        id: maxIcon
        x: parent.width - width + (root.elastic ? 0.7 : 4) + (root.elastic ? volumeSlider.trailingLabelShift : 0)
        anchors.verticalCenter: parent.verticalCenter
        height: root.iconSize
        width: height * (43.0 / 40.0)
        opacity: (root.elastic && root.dragging) ? 1.0 : (root.wide || root.elastic ? 0.45 : 0.55)
        Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }

        Image {
            id: wave1
            anchors.fill: parent
            source: "qrc:/icons/volume-max-1.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            transformOrigin: Item.Center
            SequentialAnimation {
                id: wave1Bounce
                NumberAnimation { target: wave1; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave1; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave1; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
            }
        }
        Image {
            id: wave2
            anchors.fill: parent
            source: "qrc:/icons/volume-max-2.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            transformOrigin: Item.Center
            SequentialAnimation {
                id: wave2Bounce
                PauseAnimation { duration: 50 }
                NumberAnimation { target: wave2; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave2; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave2; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
            }
        }
        Image {
            id: wave3
            anchors.fill: parent
            source: "qrc:/icons/volume-max-3.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            transformOrigin: Item.Center
            SequentialAnimation {
                id: wave3Bounce
                PauseAnimation { duration: 100 }
                NumberAnimation { target: wave3; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave3; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave3; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
            }
        }
        Image {
            id: wave4
            anchors.fill: parent
            source: "qrc:/icons/volume-max-4.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            transformOrigin: Item.Center
            SequentialAnimation {
                id: wave4Bounce
                PauseAnimation { duration: 150 }
                NumberAnimation { target: wave4; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave4; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                NumberAnimation { target: wave4; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
            }
        }
    }

    Item {
        id: track
        readonly property real baseLeft: root.elastic ? root.iconSize * 0.823 : root.iconSize * (32.0 / 40.0 - 7.0 / 36) + 2
        readonly property real baseRight: root.width - root.iconSize * (root.elastic ? 1.11 : 43.0 / 40.0)
        x: baseLeft
        width: Math.max(24, baseRight - baseLeft)
        height: parent.height

        readonly property bool expanded: mouse.containsMouse || mouse.pressed
        readonly property real targetFraction: root.dragging ? root.dragFraction : root.clamp01(root.value)

        // Portrait elastic slider (overhangs the rest-state track by growth + maxStretch)
        ElasticSlider {
            id: volumeSlider
            visible: root.elastic
            enabled: root.elastic
            x: -growth - maxStretch
            width: parent.width + 2 * (growth + maxStretch)
            height: parent.height
            minimumTrackInactiveColor: Qt.rgba(1, 1, 1, root.wide ? 0.54 : 0.62)
            maximumTrackColor: Qt.rgba(1, 1, 1, root.wide ? 0.18 : 0.19)
            value: root.clamp01(root.value)
            blendMode: "plusLighter"
            onPressedAt: function (v) { root.commitFraction(v, true) }
            onMoved: function (v) { root.commitFraction(v, false) }
        }

        // Desktop volume track
        ShaderEffect {
            visible: !root.elastic
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: Math.ceil(root.visualHeight * 2) + 2

            property vector2d size: Qt.vector2d(width, height)
            property real barHeight: track.expanded ? root.visualHeight * 2.0 : root.visualHeight
            property real progress: track.targetFraction
            property real trackAlpha: track.expanded ? 0.34 : 0.2423
            property real fillAlpha: track.expanded ? 0.56 : 0.45

            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/progress_bar.frag.qsb"

            Behavior on barHeight {
                NumberAnimation { duration: 600; easing: motionCurves.progressExpand }
            }
            Behavior on progress {
                enabled: !root.dragging
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
            Behavior on trackAlpha {
                NumberAnimation { duration: 600; easing.type: Easing.InOutQuad }
            }
            Behavior on fillAlpha {
                NumberAnimation { duration: 600; easing.type: Easing.InOutQuad }
            }
        }

        MouseArea {
            id: mouse
            enabled: !root.elastic
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            hoverEnabled: true
            preventStealing: true

            onPressed: function (ev) {
                const f = root.clamp01((ev.x - 12) / Math.max(1, track.width))
                root.commitFraction(f, true)
            }
            onPositionChanged: function (ev) {
                if (!pressed) return
                const f = root.clamp01((ev.x - 12) / Math.max(1, track.width))
                root.commitFraction(f, false)
            }
            onWheel: function (ev) {
                const delta = (ev.angleDelta.y / 120) * 0.05
                const next = root.clamp01(root.value + delta)
                root.commitFraction(next, false)
            }
        }
    }
}
