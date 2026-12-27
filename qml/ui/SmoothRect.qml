import QtQuick

// Rectangle with continuous corners: use it like a Rectangle wherever a corner shows.
// Circles and pills look the same either way and can stay plain Rectangles.
Item {
    id: root

    property color color: "white"
    property real radius: 0
    property real topLeftRadius: radius
    property real topRightRadius: radius
    property real bottomLeftRadius: radius
    property real bottomRightRadius: radius
    readonly property SmoothRectBorder border: SmoothRectBorder {}

    // Up to four colours from top to bottom, at `stops`. All the same unless set.
    property color color1: color
    property color color2: color1
    property color color3: color2
    property vector4d stops: Qt.vector4d(0, 1, 1, 1)

    ShaderEffect {
        readonly property real margin: 1
        x: -margin
        y: -margin
        width: root.width + 2 * margin
        height: root.height + 2 * margin
        blending: true
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/smooth_rect.frag.qsb"

        readonly property vector2d size: Qt.vector2d(root.width, root.height)
        readonly property vector4d corners: Qt.vector4d(root.topLeftRadius, root.topRightRadius,
                                                        root.bottomLeftRadius, root.bottomRightRadius)
        readonly property real outline: root.border.pixelAligned && root.border.width > 0
            ? Math.max(1, Math.round(root.border.width)) : root.border.width
        readonly property color outlineColor: root.border.color
        readonly property vector4d stops: root.stops
        readonly property color color0: root.color
        readonly property color color1: root.color1
        readonly property color color2: root.color2
        readonly property color color3: root.color3
    }
}
