pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

Item {
    id: root

    required property var theme
    property real progress: 0
    property real visualHeight: 6
    // macOS 15: a thin bar that never grows, with a small grey knob while the buttons are up.
    property bool classic: false
    property real knobAlpha: 0
    property bool wide: false
    // tvOS: a dim glass track with a tick at the playhead, brighter while focused.
    property bool ticked: false
    property bool focused: false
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
    // Portrait only: elastic capsule slider instead of the hover bar
    property bool elastic: false
    readonly property bool active: (!elastic && mouseArea.containsMouse) || root.dragging || root.focused
    readonly property real targetProgress: root.dragging ? root.dragFraction : Math.max(0, Math.min(1, root.progress))
    readonly property bool elasticActive: elastic && elasticSlider.isActive
    // Outward shift for the time labels under the bar (0 at rest)
    readonly property real leadingLabelShift: elastic ? elasticSlider.leadingLabelShift : 0
    readonly property real trailingLabelShift: elastic ? elasticSlider.trailingLabelShift : 0

    height: 32
    implicitHeight: 32

    // Playback progress: grows on press, no overdrag stretch
    ElasticSlider {
        id: elasticSlider
        visible: root.elastic
        enabled: root.elastic
        x: -growth - maxStretch
        width: parent.width + 2 * (growth + maxStretch)
        height: parent.height
        maxStretch: 0
        blendMode: "plusLighter"
        minimumTrackInactiveColor: Qt.rgba(1, 1, 1, 0.62)
        maximumTrackColor: Qt.rgba(1, 1, 1, 0.19)
        value: Math.max(0, Math.min(1, root.progress))
        onPressedAt: function (v) { root.dragFraction = v; root.dragging = true }
        onMoved: function (v) { root.dragFraction = v }
        onReleased: function (v) {
            root.dragFraction = v
            if (root.dragging)
                root.seekRequested(v)
            root.dragging = false
        }
    }

    // Desktop (macOS) progress bar
    ShaderEffect {
        id: bar
        visible: !root.elastic
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: Math.ceil(root.visualHeight * 2) + 2

        property vector2d size: Qt.vector2d(width, height)
        property real barHeight: root.active && !root.classic ? root.visualHeight * (root.ticked ? 1.4 : 2) : root.visualHeight
        property real progress: root.targetProgress
        property real trackAlpha: root.ticked ? (root.active ? 0.2 : 0.1) : root.classic ? 0.15
            : (root.active ? 0.34 : 0.2423)
        property real fillAlpha: root.ticked ? (root.active ? 0.5 : 0.06) : root.classic ? 0.75
            : (root.active ? 0.45 : 0.3275)

        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: root.classic ? "qrc:/shaders/oldmac_bar.frag.qsb" : "qrc:/shaders/progress_bar.frag.qsb"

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

    Rectangle {
        visible: root.ticked
        x: Math.max(0, Math.min(root.width - width, bar.progress * root.width - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(2, root.visualHeight * 0.2)
        height: bar.barHeight
        radius: width / 2
        color: "#ffffff"
        opacity: root.active ? 0.95 : 0.5
        antialiasing: true
        Behavior on opacity { NumberAnimation { duration: 220 } }
    }

    Rectangle {
        visible: root.classic && opacity > 0.001
        opacity: root.knobAlpha
        x: Math.max(0, Math.min(root.width - width, bar.progress * root.width - width / 2))
        anchors.verticalCenter: parent.verticalCenter
        width: 4
        height: 12
        radius: 1.75
        color: "#1d1d1d"
        antialiasing: true
        Rectangle {
            anchors.fill: parent
            anchors.margins: 0.5
            radius: 1.25
            color: "#d6d6d6"
            antialiasing: true
        }
    }

    MouseArea {
        id: mouseArea
        enabled: !root.elastic
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        preventStealing: true

        function fractionAt(mouseX) {
            const localX = mouseX - 10
            return Math.max(0, Math.min(1, localX / Math.max(1, root.width)))
        }

        onPressed: function (mouse) {
            root.dragFraction = fractionAt(mouse.x)
            root.dragging = true
        }
        onPositionChanged: function (mouse) {
            if (!pressed)
                return
            root.dragFraction = fractionAt(mouse.x)
        }
        onReleased: function (mouse) {
            if (!root.dragging)
                return
            root.dragFraction = fractionAt(mouse.x)
            root.seekRequested(root.dragFraction)
            root.dragging = false
        }
        onCanceled: root.dragging = false
    }
}
