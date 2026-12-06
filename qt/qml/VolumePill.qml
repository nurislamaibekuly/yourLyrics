import QtQuick
import QtQuick.Effects

// macOS top-right volume platter: AirPlay, divider, a 102 px slider and the
// speaker glyph, all inside a glass capsule.
Item {
    id: root

    required property var theme
    property real value: 0.85
    property bool airPlayAvailable: true

    signal volumeChanged(real fraction)
    signal airPlayRequested()

    implicitWidth: 200
    implicitHeight: 36
    width: implicitWidth
    height: implicitHeight

    Rectangle {
        id: glass
        anchors.fill: parent
        radius: height / 2
        color: "#24ffffff"
        border.width: 1
        border.color: "#18ffffff"
        antialiasing: true

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowBlur: 0.55
            shadowOpacity: 0.30
            shadowVerticalOffset: 10
            shadowScale: 1.01
        }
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

        Item {
            id: slider
            width: 102
            height: 22

            readonly property real fraction: Math.max(0, Math.min(1, root.value))
            readonly property real thumbRadius: sliderMouse.pressed ? 6 : 5.5

            Rectangle {
                id: track
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                height: 5
                radius: height / 2
                color: "#3dffffff"
            }

            Rectangle {
                id: fill
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, slider.width * slider.fraction)
                height: 5
                radius: height / 2
                color: "#ebffffff"
            }

            Rectangle {
                id: thumb
                x: Math.max(0, Math.min(slider.width - width,
                        slider.width * slider.fraction - width / 2))
                anchors.verticalCenter: parent.verticalCenter
                width: slider.thumbRadius * 2
                height: width
                radius: width / 2
                color: "#ffffff"

                Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            }

            MouseArea {
                id: sliderMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                preventStealing: true

                function applyAt(px) {
                    const fraction = Math.max(0, Math.min(1, px / width))
                    root.volumeChanged(fraction)
                }

                onPressed: function (mouse) { applyAt(mouse.x) }
                onPositionChanged: function (mouse) {
                    if (pressed)
                        applyAt(mouse.x)
                }
                onWheel: function (wheel) {
                    const step = wheel.angleDelta.y > 0 ? 0.05 : -0.05
                    root.volumeChanged(Math.max(0, Math.min(1, root.value + step)))
                }
            }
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
