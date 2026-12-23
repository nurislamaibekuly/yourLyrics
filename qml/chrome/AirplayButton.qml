import QtQuick

// The AirPlay icon that opens the music app picker.
Item {
    id: root

    property real iconSize: 20
    // Without it the icon is only there for looks.
    property bool sourcesSupported: false
    signal openSources()
    signal sourcesHovered()

    width: 40
    height: 40

    Image {
        anchors.centerIn: parent
        width: root.iconSize
        height: width
        source: "qrc:/icons/airplay.svg"
        fillMode: Image.PreserveAspectFit
        smooth: true
        opacity: mouse.pressed ? 0.35 : mouse.containsMouse ? 0.85 : 0.6
        Behavior on opacity { NumberAnimation { duration: 160 } }
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.sourcesSupported
        hoverEnabled: enabled
        // The list is ready by the time the click comes.
        onEntered: root.sourcesHovered()
        onClicked: root.openSources()
    }
}
