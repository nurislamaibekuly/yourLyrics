import QtQuick
import QtQuick.Window

// One borderless window per screen showing the backdrop behind the desktop
// icons. The native pinning is done by wallpaperHost.
Instantiator {
    id: root
    required property var nowPlaying
    required property var theme

    model: Qt.application.screens

    delegate: Window {
        id: win
        required property var modelData

        screen: modelData
        x: modelData.virtualX
        y: modelData.virtualY
        width: modelData.width
        height: modelData.height
        title: "yourLyrics Wallpaper"
        color: "black"
        flags: Qt.FramelessWindowHint | Qt.WindowDoesNotAcceptFocus | Qt.WindowStaysOnBottomHint
            | (Qt.platform.os === "windows" ? Qt.Tool : 0)
            | (Qt.platform.os === "osx" ? Qt.WindowTransparentForInput : 0)

        // Stop drawing while other windows hide the whole wallpaper.
        property bool covered: false

        Backdrop {
            anchors.fill: parent
            visible: !win.covered
            nowPlaying: root.nowPlaying
            animatedFrame: animatedArtProvider ? animatedArtProvider.frameUrl : ""
            theme: root.theme
            uiStyle: "macos"
            lyricsVisible: true
            drivesLoudness: false
            restWhenPaused: true
        }

        Timer {
            interval: 1000
            repeat: true
            running: true
            onTriggered: win.covered = wallpaperHost.isCovered(win)
        }

        onWidthChanged: wallpaperHost.reposition(win)
        onHeightChanged: wallpaperHost.reposition(win)
        onXChanged: wallpaperHost.reposition(win)
        onYChanged: wallpaperHost.reposition(win)

        Component.onCompleted: wallpaperHost.show(win)
        Component.onDestruction: wallpaperHost.release(win)
    }
}
