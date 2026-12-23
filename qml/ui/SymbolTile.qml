import QtQuick

// A white symbol on a rounded coloured tile, like the icons in iOS Settings.
Rectangle {
    id: root

    // Name of an icon in assets/icons, without ".png".
    property string symbol: ""
    property color tint: "#8e8e93"
    property real symbolScale: 0.62

    width: 30
    height: 30
    radius: width * 0.27
    antialiasing: true
    gradient: Gradient {
        GradientStop { position: 0; color: Qt.lighter(root.tint, 1.16) }
        GradientStop { position: 1; color: root.tint }
    }

    Image {
        anchors.centerIn: parent
        width: Math.round(root.width * root.symbolScale)
        height: width
        source: root.symbol.length > 0 ? "qrc:/icons/" + root.symbol + ".png" : ""
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
    }
}
