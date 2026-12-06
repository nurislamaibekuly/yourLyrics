pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: root

    required property var theme
    property real progress: 0
    property real visualHeight: 6
    property bool dragging: false

    signal seekRequested(real fraction)

    height: 18
    implicitHeight: 18

    Rectangle {
        id: track
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: mouseArea.containsMouse || mouseArea.pressed ? root.visualHeight * 2 : root.visualHeight
        radius: height / 2
        color: mouseArea.containsMouse || mouseArea.pressed
               ? "#57ffffff" : root.theme.progressTrack

        Behavior on height {
            NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on color {
            ColorAnimation { duration: 220 }
        }

        Rectangle {
            width: Math.max(0, Math.min(parent.width, parent.width * Math.max(0, Math.min(1, root.progress))))
            height: parent.height
            radius: parent.radius
            color: mouseArea.containsMouse || mouseArea.pressed
                   ? "#73ffffff" : root.theme.progressFill

            Behavior on width {
                enabled: !root.dragging
                NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
            }
        }
    }

    MouseArea {
        id: mouseArea
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        preventStealing: true

        function seekAt(x) {
            const fraction = Math.max(0, Math.min(1, x / width))
            root.seekRequested(fraction)
        }

        onPressed: function (mouse) {
            root.dragging = true
            seekAt(mouse.x)
        }
        onPositionChanged: function (mouse) {
            if (pressed)
                seekAt(mouse.x)
        }
        onReleased: root.dragging = false
        onCanceled: root.dragging = false
    }
}
