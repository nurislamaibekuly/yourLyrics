pragma ComponentBehavior: Bound

import QtQuick

// Invisible grab strips around the frameless window. Each strip asks the
// platform window to start its native resize gesture, which keeps the
// behaviour and cursor identical to a normal macOS window.
Item {
    id: root

    required property var window
    property int edgeSize: 6
    property int cornerSize: 14

    component EdgeHandle: MouseArea {
        property int edges: 0
        property int cursor: Qt.ArrowCursor

        cursorShape: cursor
        acceptedButtons: Qt.LeftButton
        hoverEnabled: true
        onPressed: function(mouse) {
            windowController.beginResize(root.window, edges, mapToGlobal(mouse.x, mouse.y))
        }
        onPositionChanged: function(mouse) {
            if (pressed) windowController.updateDrag(mapToGlobal(mouse.x, mouse.y))
        }
        onReleased: windowController.endDrag()
        onCanceled: windowController.endDrag()
    }

    // Edges.
    EdgeHandle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.edgeSize
        edges: Qt.TopEdge
        cursor: Qt.SizeVerCursor
    }

    EdgeHandle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: root.edgeSize
        edges: Qt.BottomEdge
        cursor: Qt.SizeVerCursor
    }

    EdgeHandle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: root.edgeSize
        edges: Qt.LeftEdge
        cursor: Qt.SizeHorCursor
    }

    EdgeHandle {
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.right: parent.right
        width: root.edgeSize
        edges: Qt.RightEdge
        cursor: Qt.SizeHorCursor
    }

    // Corners sit above the edge strips so their diagonal cursor wins.
    EdgeHandle {
        anchors.left: parent.left
        anchors.top: parent.top
        width: root.cornerSize
        height: root.cornerSize
        edges: Qt.TopEdge | Qt.LeftEdge
        cursor: Qt.SizeFDiagCursor
        z: 2
    }

    EdgeHandle {
        anchors.right: parent.right
        anchors.top: parent.top
        width: root.cornerSize
        height: root.cornerSize
        edges: Qt.TopEdge | Qt.RightEdge
        cursor: Qt.SizeBDiagCursor
        z: 2
    }

    EdgeHandle {
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: root.cornerSize
        height: root.cornerSize
        edges: Qt.BottomEdge | Qt.LeftEdge
        cursor: Qt.SizeBDiagCursor
        z: 2
    }

    EdgeHandle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        width: root.cornerSize
        height: root.cornerSize
        edges: Qt.BottomEdge | Qt.RightEdge
        cursor: Qt.SizeFDiagCursor
        z: 2
    }
}
