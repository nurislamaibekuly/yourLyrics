pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

Item {
    id: root

    required property var window
    required property var appWindow
    required property var theme
    readonly property bool phoneChrome: appWindow.effectiveUiStyle === "ios" && appWindow.uiStyle !== "ipados" && !appWindow.flush
    readonly property real trafficLightX: phoneChrome ? 30 : 19
    readonly property real trafficLightY: phoneChrome ? 24 : 19

    // The whole top strip drags the frameless window. Mouse areas belonging to
    // the traffic lights and the volume pill sit above it.
    Item {
        id: dragRegion
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: root.theme.titlebarHeight
        z: 1

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onPressed: function(mouse) { windowController.beginMove(root.appWindow, mapToGlobal(mouse.x, mouse.y)) }
            onPositionChanged: function(mouse) { if (pressed) windowController.updateDrag(mapToGlobal(mouse.x, mouse.y)) }
            onReleased: windowController.endDrag()
            onCanceled: windowController.endDrag()
            onDoubleClicked: {
                if (root.appWindow.visibility === Window.Maximized)
                    root.appWindow.showNormal()
                else
                    root.appWindow.showMaximized()
            }
        }
    }

    Item {
        id: trafficGroup
        objectName: "trafficLightGroup"
        visible: !root.appWindow.fullscreen
        x: root.trafficLightX - 12
        y: root.trafficLightY - 12
        width: row.width + 24
        height: 36
        z: 2

        property bool revealed: hover.hovered

        HoverHandler {
            id: hover
        }

        Row {
            id: row
            x: 12
            y: 12
            spacing: 8

            TrafficLight {
                action: "close"
            }
            TrafficLight {
                action: "minimize"
            }
            TrafficLight {
                action: "maximize"
            }
            TrafficLight {
                action: "pin"
            }
        }
    }

    component TrafficLight: Item {
        id: light

        property string action: "close"
        readonly property bool isPin: action === "pin"
        readonly property bool isClose: action === "close"
        readonly property bool isMinimize: action === "minimize"
        readonly property bool isMaximize: action === "maximize"
        readonly property bool active: isPin && root.appWindow.pinned

        width: 12
        height: 12

        Rectangle {
            id: dot
            anchors.fill: parent
            radius: 6
            color: light.isClose ? "#ff5f57"
                 : light.isMinimize ? "#febc2e"
                 : light.isMaximize ? "#28c840"
                 : light.active ? "#0a84ff" : "#38ffffff"
            opacity: trafficGroup.revealed ? 1 : 0
            scale: trafficGroup.revealed ? 1 : 0.85

            Behavior on opacity {
                NumberAnimation {
                    duration: trafficGroup.revealed ? 160 : 220
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: trafficGroup.revealed ? 160 : 220
                    easing.type: Easing.OutCubic
                }
            }

            Image {
                anchors.centerIn: parent
                width: 8
                height: 8
                source: light.isClose ? "qrc:/shared/icons/window-close.png"
                      : light.isMinimize ? "qrc:/shared/icons/window-minimize.png"
                      : light.isMaximize
                        ? (root.appWindow.visibility === Window.Maximized
                           ? "qrc:/shared/icons/window-restore.png"
                           : "qrc:/shared/icons/window-maximize.png")
                        : "qrc:/shared/icons/window-pin.png"
                opacity: trafficGroup.revealed ? (light.isPin && light.active ? 0.95 : 0.72) : 0
                smooth: true
                fillMode: Image.PreserveAspectFit
            }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.ArrowCursor
            onClicked: {
                if (light.isClose) {
                    root.appWindow.close()
                } else if (light.isMinimize) {
                    root.appWindow.showMinimized()
                } else if (light.isMaximize) {
                    if (root.appWindow.visibility === Window.Maximized)
                        root.appWindow.showNormal()
                    else
                        root.appWindow.showMaximized()
                } else if (light.isPin) {
                    root.appWindow.setPinned(!root.appWindow.pinned)
                }
            }
        }
    }
}
