pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: root

    required property var nowPlaying
    required property var theme
    property real windowHeight: 935

    readonly property real playerSize: Math.max(theme.playerMinSize, windowHeight * theme.playerSizeRatio)
    readonly property real auxSize: Math.max(theme.auxMinSize, windowHeight * theme.auxSizeRatio)
    readonly property real gap: Math.max(12, windowHeight * 0.015)

    height: playerSize

    component TransportButton: Item {
        id: button

        property string iconSource: ""
        property real iconWidth: root.playerSize * 0.56
        property real iconHeight: iconWidth
        property bool available: true
        signal activated()

        width: root.playerSize
        height: root.playerSize
        opacity: available ? 1 : 0.4

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: mouse.containsMouse || mouse.pressed ? "#22000000" : "transparent"
            Behavior on color { ColorAnimation { duration: 160 } }
        }

        Image {
            id: glyph
            anchors.centerIn: parent
            width: button.iconWidth
            height: button.iconHeight
            source: button.iconSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: button.available ? 1 : 0.6
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: {
                if (button.available)
                    button.activated()
            }
        }
    }

    component AuxButton: Item {
        id: aux

        property string iconSource: ""
        property bool active: false
        signal activated()

        width: root.auxSize
        height: root.auxSize

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: aux.active ? "#2bffffff" : mouse.containsMouse ? "#1cffffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 180 } }
        }

        Image {
            anchors.centerIn: parent
            width: root.auxSize * 0.48
            height: width
            source: aux.iconSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: aux.active ? 1.0 : mouse.containsMouse ? 0.9 : 0.68
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: aux.activated()
        }
    }

    Row {
        anchors.centerIn: parent
        spacing: root.gap

        TransportButton {
            iconSource: "qrc:/icons/previous.svg"
            iconWidth: root.playerSize * 0.70
            iconHeight: root.playerSize * 0.44
            available: root.nowPlaying.controlsAvailable
            onActivated: root.nowPlaying.previous()
        }

        TransportButton {
            id: playButton
            iconSource: root.nowPlaying.playing ? "qrc:/icons/pause.svg" : "qrc:/icons/play.svg"
            iconWidth: root.playerSize * 0.56
            iconHeight: root.playerSize * 0.56
            available: root.nowPlaying.controlsAvailable
            onActivated: root.nowPlaying.togglePlay()

            onIconSourceChanged: iconPop.restart()

            SequentialAnimation {
                id: iconPop
                NumberAnimation { target: playButton; property: "scale"; to: 0.84; duration: 90; easing.type: Easing.OutCubic }
                NumberAnimation { target: playButton; property: "scale"; to: 1.0; duration: 280; easing.type: Easing.OutBack; easing.overshoot: 1.6 }
            }
        }

        TransportButton {
            iconSource: "qrc:/icons/next.svg"
            iconWidth: root.playerSize * 0.70
            iconHeight: root.playerSize * 0.44
            available: root.nowPlaying.controlsAvailable
            onActivated: root.nowPlaying.next()
        }
    }

    AuxButton {
        id: shuffleButton
        x: -root.auxSize * 0.18
        anchors.verticalCenter: parent.verticalCenter
        iconSource: "qrc:/icons/shuffle.svg"
        active: false
        onActivated: active = !active
    }

    AuxButton {
        id: repeatButton
        x: parent.width - width + root.auxSize * 0.18
        anchors.verticalCenter: parent.verticalCenter
        iconSource: "qrc:/icons/repeat.svg"
        active: false
        onActivated: active = !active
    }
}
