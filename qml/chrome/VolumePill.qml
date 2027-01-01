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
    signal airPlayRequested(Item anchor)
    signal airPlayHovered()

    implicitWidth: appSettings.airplayShown && appSettings.volumeShown ? 200 : contents.implicitWidth + 26
    implicitHeight: 36
    width: implicitWidth
    height: implicitHeight

    transform: [
        Scale {
            origin.x: root.width * 0.5
            origin.y: root.height * 0.5
            xScale: root.liquidGlass ? platter.glass.hostScaleX : 1.0
            yScale: root.liquidGlass ? platter.glass.hostScaleY : 1.0
        },
        Translate {
            x: root.liquidGlass ? platter.glass.hostTx : 0.0
            y: root.liquidGlass ? platter.glass.hostTy : 0.0
        }
    ]

    GlassPillSurface {
        id: platter
        anchors.fill: parent
        backdropSource: root.backdropSource
        liquidGlass: root.liquidGlass
        dark: true
        pressScaleAmount: 0.06
        pressTranslateAmount: 8.0
    }

    MouseArea {
        anchors.fill: parent
        preventStealing: true
        cursorShape: Qt.ArrowCursor
        onPressed: function (ev) {
            if (!root.liquidGlass) return
            const g = mapToItem(root.parent, ev.x, ev.y)
            const l = mapToItem(platter.glass, ev.x, ev.y)
            platter.glass.beginPress(g.x, g.y, l.x, l.y)
        }
        onPositionChanged: function (ev) {
            if (!pressed || !root.liquidGlass) return
            const g = mapToItem(root.parent, ev.x, ev.y)
            const l = mapToItem(platter.glass, ev.x, ev.y)
            platter.glass.updatePress(g.x, g.y, l.x, l.y)
        }
        onReleased: if (root.liquidGlass) platter.glass.endPress()
        onCanceled: if (root.liquidGlass) platter.glass.endPress()
    }

    Row {
        id: contents
        x: 13
        anchors.verticalCenter: parent.verticalCenter
        spacing: 11

        Item {
            id: airPlayButton
            visible: appSettings.airplayShown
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
                onPressed: function (ev) {
                    if (!root.liquidGlass) return
                    const g = mapToItem(root.parent, ev.x, ev.y)
                    const l = mapToItem(platter.glass, ev.x, ev.y)
                    platter.glass.beginPress(g.x, g.y, l.x, l.y)
                }
                onPositionChanged: function (ev) {
                    if (!pressed || !root.liquidGlass) return
                    const g = mapToItem(root.parent, ev.x, ev.y)
                    const l = mapToItem(platter.glass, ev.x, ev.y)
                    platter.glass.updatePress(g.x, g.y, l.x, l.y)
                }
                onReleased: if (root.liquidGlass) platter.glass.endPress()
                onCanceled: if (root.liquidGlass) platter.glass.endPress()
                onClicked: root.airPlayRequested(airPlayButton)
                onEntered: root.airPlayHovered()
            }
        }

        Rectangle {
            visible: appSettings.airplayShown && appSettings.volumeShown
            width: 1
            height: 17
            anchors.verticalCenter: parent.verticalCenter
            color: "#38ffffff"
        }

        LiquidGlassSlider {
            visible: appSettings.volumeShown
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
            visible: appSettings.volumeShown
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
