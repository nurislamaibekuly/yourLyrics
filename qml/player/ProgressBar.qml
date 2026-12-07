pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

Item {
    id: root

    required property var theme
    property real progress: 0
    property real visualHeight: 6
    property bool brightFill: false
    property bool wide: false
    property bool dragging: false
    property real dragFraction: 0

    signal seekRequested(real fraction)

    function cancelDrag() {
        if (dragging)
            dragging = false
    }

    onVisibleChanged: if (!visible) cancelDrag()
    onEnabledChanged: if (!enabled) cancelDrag()
    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (root.Window.window && !root.Window.window.active)
                root.cancelDrag()
        }
    }

    readonly property bool isAndroid: Qt.platform.os === "android"
    readonly property bool active: mouseArea.containsMouse || root.dragging
    readonly property real targetProgress: root.dragging ? root.dragFraction : Math.max(0, Math.min(1, root.progress))

    // ElasticSlider.playbackProgress config (exclusively for Android, from yourMusic/ElasticSlider.swift)
    readonly property real elasticInactiveH: wide ? 5.5 : 7.0
    readonly property real elasticActiveH: wide ? 13.0 : 16.0
    readonly property real elasticGrowth: wide ? 6.0 : 7.0
    readonly property real elasticPadX: isAndroid ? (root.dragging ? 0.0 : elasticGrowth) : 0.0
    readonly property bool elasticActive: isAndroid && root.dragging

    height: 32
    implicitHeight: 32

    // Android ElasticSlider rendering (capsule grows vertically & horizontally on press)
    Item {
        id: elasticHost
        visible: root.isAndroid
        anchors.fill: parent

        property real curPadX: root.elasticPadX
        property real curHeight: root.dragging ? root.elasticActiveH : root.elasticInactiveH

        Behavior on curPadX {
            NumberAnimation {
                duration: 300
                easing.type: Easing.OutBack
                easing.overshoot: 1.35
            }
        }
        Behavior on curHeight {
            NumberAnimation {
                duration: 300
                easing.type: Easing.OutBack
                easing.overshoot: 1.35
            }
        }

        ShaderEffect {
            x: -root.elasticGrowth + elasticHost.curPadX
            width: Math.max(8, parent.width + (root.elasticGrowth - elasticHost.curPadX) * 2)
            anchors.verticalCenter: parent.verticalCenter
            height: Math.ceil(root.elasticActiveH) + 6

            property vector2d size: Qt.vector2d(width, height)
            property real barHeight: elasticHost.curHeight
            property real progress: root.targetProgress
            property real trackAlpha: root.wide ? 0.18 : 0.22
            property real fillAlpha: root.dragging ? 1.0 : (root.wide ? 0.50 : 0.62)

            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/progress_bar.frag.qsb"

            Behavior on progress {
                enabled: !root.dragging
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
            Behavior on fillAlpha {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
        }
    }

    // Desktop (macOS) progress bar
    ShaderEffect {
        id: bar
        visible: !root.isAndroid
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Math.ceil(root.visualHeight * 2) + 2

        property vector2d size: Qt.vector2d(width, height)
        property real barHeight: root.active ? root.visualHeight * 2 : root.visualHeight
        property real progress: root.targetProgress
        property real trackAlpha: root.brightFill
            ? (root.active ? 0.32 : 0.22)
            : (root.active ? 0.34 : 0.2423)
        property real fillAlpha: root.brightFill
            ? (root.active ? 0.95 : 0.86)
            : (root.active ? 0.45 : 0.3275)

        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/progress_bar.frag.qsb"

        Behavior on barHeight {
            NumberAnimation {
                duration: 600
                easing: motionCurves.progressExpand
            }
        }
        Behavior on progress {
            enabled: !root.dragging
            NumberAnimation {
                duration: 120
                easing.type: Easing.OutCubic
            }
        }
        Behavior on trackAlpha {
            NumberAnimation { duration: 600; easing.type: Easing.InOutQuad }
        }
        Behavior on fillAlpha {
            NumberAnimation { duration: 600; easing.type: Easing.InOutQuad }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        preventStealing: true

        property real dragStartX: 0
        property real dragStartValue: 0

        function fractionAt(mouseX) {
            const localX = mouseX - 10
            return Math.max(0, Math.min(1, localX / Math.max(1, root.width)))
        }

        onPressed: function (mouse) {
            if (root.isAndroid) {
                dragStartX = mouse.x
                dragStartValue = Math.max(0, Math.min(1, root.progress))
                root.dragFraction = dragStartValue
            } else {
                root.dragFraction = fractionAt(mouse.x)
            }
            root.dragging = true
        }
        onPositionChanged: function (mouse) {
            if (!pressed)
                return
            if (root.isAndroid) {
                const activeW = Math.max(1, root.width + root.elasticGrowth * 2)
                const next = dragStartValue + (mouse.x - dragStartX) / activeW
                root.dragFraction = Math.max(0, Math.min(1, next))
            } else {
                root.dragFraction = fractionAt(mouse.x)
            }
        }
        onReleased: function (mouse) {
            if (!root.dragging)
                return
            if (!root.isAndroid)
                root.dragFraction = fractionAt(mouse.x)
            root.seekRequested(root.dragFraction)
            root.dragging = false
        }
        onCanceled: root.dragging = false
    }
}
