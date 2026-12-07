pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

// Inline volume bar:
// - Android: ports yourMusic/Features/Player/ElasticSlider.swift (.volume config:
//   relative drag, bouncy vertical/horizontal expansion, elastic overdrag stretch &
//   track narrowing, side speaker offset & brightness sync).
// - Desktop: frosted pill (600ms progressExpand).
// - Both platforms: 4-wave staggered speaker bounce (0/50/100/150ms).
Item {
    id: root

    required property var theme
    property real value: 0.75
    property real visualHeight: 6
    property bool wide: false

    signal volumeChanged(real fraction)

    readonly property bool isAndroid: Qt.platform.os === "android"
    readonly property bool dragging: mouse.pressed
    property real dragFraction: value
    property real lastVolumeFraction: value

    // ElasticSlider.volume config (exclusively for Android)
    readonly property real elasticInactiveH: wide ? 5.5 : 7.0
    readonly property real elasticActiveH: wide ? 13.0 : 16.0
    readonly property real elasticGrowth: wide ? 6.0 : 7.0
    readonly property real elasticMaxStretch: wide ? 7.0 : 8.0
    readonly property real elasticNarrowing: wide ? 3.5 : 4.0
    readonly property real elasticPushRatio: 0.2
    readonly property real elasticPullRatio: 0.5

    property real stretchingValue: 0.0
    readonly property real activeTrackW: Math.max(24, track.width)
    readonly property real stretchLimit: {
        if (!isAndroid || elasticMaxStretch <= 0 || activeTrackW <= 0) return 1.0
        const lim = elasticMaxStretch / activeTrackW / elasticPushRatio
        return lim > 0 ? lim : 1.0
    }
    readonly property real normalizedStretch: isAndroid
        ? Math.max(-1.0, Math.min(1.0, stretchingValue / stretchLimit))
        : 0.0
    readonly property real targetLeadingStretch: {
        if (!isAndroid) return 0.0
        const s = Math.abs(normalizedStretch) * elasticMaxStretch
        return normalizedStretch < 0 ? s : -s * elasticPullRatio
    }
    readonly property real targetTrailingStretch: {
        if (!isAndroid) return 0.0
        const s = Math.abs(normalizedStretch) * elasticMaxStretch
        return normalizedStretch > 0 ? s : -s * elasticPullRatio
    }

    property real leadingStretch: 0.0
    property real trailingStretch: 0.0
    property real elasticPad: isAndroid ? elasticGrowth : 0.0

    Behavior on leadingStretch {
        enabled: !root.dragging
        NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.35 }
    }
    Behavior on trailingStretch {
        enabled: !root.dragging
        NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.35 }
    }
    Behavior on elasticPad {
        NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.35 }
    }

    onTargetLeadingStretchChanged: leadingStretch = targetLeadingStretch
    onTargetTrailingStretchChanged: trailingStretch = targetTrailingStretch
    onDraggingChanged: {
        elasticPad = isAndroid ? (dragging ? 0.0 : elasticGrowth) : 0.0
        if (!dragging) {
            stretchingValue = 0.0
            leadingStretch = 0.0
            trailingStretch = 0.0
        }
    }

    onVisibleChanged: if (!visible) stretchingValue = 0.0
    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (root.Window.window && !root.Window.window.active)
                root.stretchingValue = 0.0
        }
    }

    height: 40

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
        x: -7 + (root.isAndroid ? (root.elasticPad - root.leadingStretch - root.elasticGrowth) : 0)
        anchors.verticalCenter: parent.verticalCenter
        height: 36
        width: height * (32.0 / 40.0)
        source: "qrc:/icons/volume-min.svg"
        fillMode: Image.PreserveAspectFit
        smooth: true
        opacity: (root.isAndroid && root.dragging) ? 1.0 : (root.wide ? 0.45 : 0.55)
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
        x: parent.width - width + 4 + (root.isAndroid ? (root.trailingStretch - root.elasticPad + root.elasticGrowth) : 0)
        anchors.verticalCenter: parent.verticalCenter
        height: 36
        width: height * (43.0 / 40.0)
        opacity: (root.isAndroid && root.dragging) ? 1.0 : (root.wide ? 0.45 : 0.55)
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
        readonly property real baseLeft: -7 + 36 * (32.0 / 40.0) + 2
        readonly property real baseRight: root.width - 36 * (43.0 / 40.0) + 4 - 4
        x: baseLeft
        width: Math.max(24, baseRight - baseLeft)
        height: parent.height

        readonly property bool expanded: mouse.containsMouse || mouse.pressed
        readonly property real targetFraction: root.dragging ? root.dragFraction : root.clamp01(root.value)

        // Android ElasticSlider track (stretches past ends & narrows under overdrag)
        Item {
            visible: root.isAndroid
            anchors.fill: parent

            readonly property real padL: root.elasticPad - root.leadingStretch - root.elasticGrowth
            readonly property real padR: root.elasticPad - root.trailingStretch - root.elasticGrowth
            property real curH: root.dragging
                ? Math.max(3.0, root.elasticActiveH - Math.abs(root.normalizedStretch) * root.elasticNarrowing)
                : root.elasticInactiveH

            Behavior on curH {
                enabled: !root.dragging
                NumberAnimation { duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.35 }
            }

            ShaderEffect {
                x: parent.padL
                width: Math.max(8, parent.width - parent.padL - parent.padR)
                anchors.verticalCenter: parent.verticalCenter
                height: Math.ceil(root.elasticActiveH) + 6

                property vector2d size: Qt.vector2d(width, height)
                property real barHeight: parent.curH
                property real progress: track.targetFraction
                property real trackAlpha: root.wide ? 0.18 : 0.22
                property real fillAlpha: root.dragging ? 1.0 : (root.wide ? 0.54 : 0.62)

                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/progress_bar.frag.qsb"

                Behavior on progress {
                    enabled: !root.dragging
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }
                Behavior on fillAlpha {
                    NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
                }
            }
        }

        // Desktop volume track
        ShaderEffect {
            visible: !root.isAndroid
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
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            hoverEnabled: true
            preventStealing: true

            property real dragStartX: 0
            property real dragStartValue: 0

            onPressed: function (ev) {
                if (root.isAndroid) {
                    dragStartX = ev.x
                    dragStartValue = root.clamp01(root.value)
                    root.stretchingValue = 0.0
                    root.commitFraction(dragStartValue, true)
                } else {
                    const f = root.clamp01((ev.x - 12) / Math.max(1, track.width))
                    root.commitFraction(f, true)
                }
            }
            onPositionChanged: function (ev) {
                if (!pressed) return
                if (root.isAndroid) {
                    const activeW = Math.max(1, track.width + root.elasticGrowth * 2)
                    const raw = dragStartValue + (ev.x - dragStartX) / activeW
                    if (raw < 0)
                        root.stretchingValue = raw
                    else if (raw > 1)
                        root.stretchingValue = raw - 1.0
                    else
                        root.stretchingValue = 0.0
                    root.commitFraction(root.clamp01(raw), false)
                } else {
                    const f = root.clamp01((ev.x - 12) / Math.max(1, track.width))
                    root.commitFraction(f, false)
                }
            }
            onReleased: {
                root.stretchingValue = 0.0
            }
            onCanceled: {
                root.stretchingValue = 0.0
            }
            onWheel: function (ev) {
                const delta = (ev.angleDelta.y / 120) * 0.05
                const next = root.clamp01(root.value + delta)
                root.commitFraction(next, false)
            }
        }
    }
}
