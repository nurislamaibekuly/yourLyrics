import QtQuick

// The icon of a music app, or a symbol where the platform has none.
Item {
    id: root

    // The app's id; empty for "whichever is playing".
    property string app: ""

    SymbolTile {
        anchors.fill: parent
        visible: icon.status !== Image.Ready
        symbol: root.app.length > 0 ? "sf-music-note" : "sf-sparkle"
        tint: root.app.length > 0 ? "#ff375f" : "#5e5ce6"
    }
    Image {
        id: icon
        anchors.centerIn: parent
        // Mac icons come with a margin around them.
        width: parent.width * (Qt.platform.os === "osx" ? 1.2 : 1)
        height: width
        source: root.app.length > 0 ? "image://appicon/" + encodeURIComponent(root.app) : ""
        sourceSize: Qt.size(160, 160)
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
    }
}
