import QtQuick
import "../solarium"

// macOS top-right volume platter: AirPlay, divider, 102px LiquidGlassSlider,
// and speaker glyph inside a Solarium Liquid Glass capsule (with frosted fallback).
Item {
    id: root

    required property var theme
    property Item backdropSource: null
    property bool liquidGlass: true
    property real value: 0.85
    property bool airPlayAvailable: true

    signal volumeChanged(real fraction)
    signal airPlayRequested()

    implicitWidth: 200
    implicitHeight: 36
    width: implicitWidth
    height: implicitHeight

    GlassPillSurface {
        id: platter
        anchors.fill: parent
        backdropSource: root.backdropSource
        liquidGlass: root.liquidGlass
        dark: true
    }

    Row {
        x: 13
        anchors.verticalCenter: parent.verticalCenter
        spacing: 11

        Item {
            id: airPlayButton
            width: 17
            height: 17
            anchors.verticalCenter: parent.verticalCenter

            Image {
                anchors.fill: parent
                source: "qrc:/icons/airplay.svg"
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: airPlayMouse.containsMouse ? 1.0 : 0.92

                Behavior on opacity { NumberAnimation { duration: 140 } }
            }

            MouseArea {
                id: airPlayMouse
                anchors.fill: parent
                preventStealing: true
                hoverEnabled: true
                cursorShape: Qt.ArrowCursor
                onClicked: root.airPlayRequested()
            }
        }

        Rectangle {
            width: 1
            height: 17
            anchors.verticalCenter: parent.verticalCenter
            color: "#38ffffff"
        }

        LiquidGlassSlider {
            width: 102
            height: 22
            anchors.verticalCenter: parent.verticalCenter
            value: root.value
            liquidGlass: root.liquidGlass
            dark: true
            backdropSource: platter.surfaceItem
            onMoved: function (fraction) { root.volumeChanged(fraction) }
        }

        Item {
            width: 21
            height: 15
            anchors.verticalCenter: parent.verticalCenter

            Image {
                anchors.fill: parent
                source: "qrc:/icons/speaker.svg"
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: 0.92
            }
        }
    }
}
