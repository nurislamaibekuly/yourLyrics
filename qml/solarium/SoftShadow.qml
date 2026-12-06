import QtQuick

// Qt 6.8+ compatible GPU rounded-rectangle drop shadow (replaces Qt 6.9 RectangularShadow).
Item {
    id: root

    property real offsetX: 0
    property real offsetY: 0
    property real radius: 0
    property real blur: 10
    property real spread: 0
    property color color: "#40000000"

    readonly property real pad: Math.ceil(Math.max(0, blur) * 0.7 + Math.max(0, spread) + 2)

    ShaderEffect {
        x: root.offsetX - root.pad
        y: root.offsetY - root.pad
        width: root.width + root.pad * 2
        height: root.height + root.pad * 2
        visible: root.width > 0 && root.height > 0 && root.color.a > 0.001
        blending: true
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/soft_shadow.frag.qsb"

        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d boxSize: Qt.vector2d(Math.max(1, root.width), Math.max(1, root.height))
        property real radius: root.radius
        property real blur: root.blur
        property real spread: root.spread
        property color color: root.color
    }
}
