import QtQuick
import "../solarium"

// The time over the line picked with the remote on the tvOS layout: where playback
// goes when it is pressed.
Item {
    id: root

    required property var theme
    // Pixels per tvOS point.
    property real point: 1
    property real seconds: 0
    property bool shown: false

    width: 16 * point + icon.width + 4 * point + label.implicitWidth + 16 * point
    height: Math.round(label.implicitHeight + 20 * point)

    opacity: shown ? 1 : 0
    visible: opacity > 0.001
    Behavior on opacity {
        NumberAnimation { duration: 200; easing.type: Easing.InOutQuad }
    }

    function clock(value) {
        const total = Math.max(0, Math.floor(value))
        const pad = function (n) { return n < 10 ? "0" + n : String(n) }
        const h = Math.floor(total / 3600)
        const m = Math.floor(total / 60) % 60
        return h > 0 ? h + ":" + pad(m) + ":" + pad(total % 60) : m + ":" + pad(total % 60)
    }

    SoftShadow {
        anchors.fill: parent
        offsetY: 8 * root.point
        radius: height / 2
        blur: 20 * root.point
        spread: 0
        color: "#26000000"
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: "#f5f5f7"
        antialiasing: true
    }

    Item {
        id: icon
        x: 16 * root.point
        width: 16 * root.point
        height: width
        anchors.verticalCenter: parent.verticalCenter

        // play.svg is white, so the shape is drawn here in the label's black.
        Canvas {
            anchors.fill: parent
            renderStrategy: Canvas.Cooperative
            onWidthChanged: requestPaint()
            onPaint: {
                const c = getContext("2d")
                c.reset()
                c.fillStyle = "#000000"
                c.scale(width / 18, height / 18)
                c.translate(-3, -3)
                c.beginPath()
                c.moveTo(4, 6.8)
                c.lineTo(4, 17.2)
                c.quadraticCurveTo(4, 21, 7.31, 19.14)
                c.lineTo(18.26, 12.98)
                c.quadraticCurveTo(20, 12, 18.26, 11.02)
                c.lineTo(7.31, 4.86)
                c.quadraticCurveTo(4, 3, 4, 6.8)
                c.fill()
            }
        }
    }

    Text {
        id: label
        x: icon.x + icon.width + 4 * root.point
        anchors.verticalCenter: parent.verticalCenter
        text: root.clock(root.seconds)
        color: "#000000"
        font.family: root.theme.fontFamily
        font.pixelSize: Math.max(11, 23 * root.point)
        font.weight: Font.Medium
        font.features: ({ "tnum": 1 })
    }
}
