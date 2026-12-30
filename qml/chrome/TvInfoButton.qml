import QtQuick
import "../solarium"

// The Info button at the bottom left of the tvOS layout.
Item {
    id: root

    required property var theme
    property Item backdropSource: null
    property bool liquidGlass: true
    property bool focused: false
    signal clicked()

    width: height * 1.72

    property real focusProgress: focused ? 1.0 : 0.0
    Behavior on focusProgress {
        NumberAnimation {
            duration: 220
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
    }
    scale: 1.0 + 0.08 * focusProgress

    // The glass squishes and stretches under a press, as on the other buttons.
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
        pressScaleAmount: 0.08
        pressTranslateAmount: 8.0
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: "#f2f2f5"
        // Frosted pills have no glass to react, so they light up instead.
        opacity: Math.max(root.focusProgress, mouse.pressed && !root.liquidGlass ? 0.18 : 0)
        visible: opacity > 0.001
        antialiasing: true
    }

    Text {
        anchors.centerIn: parent
        text: "Info"
        color: Qt.tint("#ffffff", Qt.rgba(0.07, 0.07, 0.08, root.focusProgress))
        font.family: root.theme.fontFamily
        font.pixelSize: root.height * 0.38
        font.weight: Font.DemiBold
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        cursorShape: Qt.ArrowCursor
        onClicked: root.clicked()
    }

    Accessible.role: Accessible.Button
    Accessible.name: "Info"
    Accessible.onPressAction: root.clicked()
}
