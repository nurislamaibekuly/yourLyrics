pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

Item {
    id: root

    required property var appWindow
    required property var theme
    property bool lyricsVisible: true
    property real buttonSize: 23

    signal toggleLyrics()

    width: buttonSize
    height: buttonSize

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: mouse.containsMouse || menu.open ? "#3affffff" : "#24ffffff"
        border.width: 1
        border.color: "#14ffffff"
        Behavior on color { ColorAnimation { duration: 160 } }
    }

    Image {
        anchors.centerIn: parent
        width: root.buttonSize * 0.68
        height: width
        source: "qrc:/shared/icons/dots.svg"
        fillMode: Image.PreserveAspectFit
        smooth: true
        opacity: 0.92
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        onClicked: menu.open = !menu.open
    }

    Item {
        id: menu

        property bool open: false
        visible: open
        x: root.width + 10
        y: -8

        width: 196
        height: menuColumn.implicitHeight + 12

        Rectangle {
            anchors.fill: parent
            radius: 14
            color: "#f01b1b1d"
            border.width: 1
            border.color: "#28ffffff"

            layer.enabled: true
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowBlur: 0.8
                shadowOpacity: 0.4
                shadowVerticalOffset: 8
                shadowScale: 1.02
            }
        }

        Column {
            id: menuColumn
            x: 6
            y: 6
            width: parent.width - 12

            MenuItem {
                text: root.lyricsVisible ? "Hide Lyrics" : "Show Lyrics"
                onActivated: {
                    menu.open = false
                    root.toggleLyrics()
                }
            }
            MenuItem {
                text: root.appWindow.pinned ? "Unpin Window" : "Keep on Top"
                onActivated: {
                    menu.open = false
                    const next = !root.appWindow.pinned
                    let flags = root.appWindow.flags
                    if (next)
                        flags |= Qt.WindowStaysOnTopHint
                    else
                        flags &= ~Qt.WindowStaysOnTopHint
                    root.appWindow.pinned = next
                    root.appWindow.flags = flags
                    root.appWindow.show()
                }
            }

            Rectangle {
                width: parent.width - 12
                x: 6
                height: 1
                color: "#1fffffff"
            }

            MenuItem {
                text: "Quit yourLyrics"
                destructive: true
                onActivated: {
                    menu.open = false
                    root.appWindow.close()
                }
            }
        }
    }

    component MenuItem: Item {
        id: item

        property string text: ""
        property bool destructive: false
        signal activated()

        width: parent ? parent.width : 0
        height: 34

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: 2
            anchors.rightMargin: 2
            radius: 8
            color: itemMouse.containsMouse ? "#2affffff" : "transparent"
        }

        Text {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            text: item.text
            color: item.destructive ? "#ff8b84" : "#f2ffffff"
            font.family: root.theme.fontFamily
            font.pixelSize: 13
            font.weight: Font.Normal
            verticalAlignment: Text.AlignVCenter
        }

        MouseArea {
            id: itemMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: item.activated()
        }
    }
}
