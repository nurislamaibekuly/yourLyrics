import QtQuick
import QtQuick.Window

Window {
    id: mainWindow

    width: 1335
    height: 935
    minimumWidth: 800
    minimumHeight: 600
    visible: true
    title: "yourLyrics"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    property bool lyricsVisible: true
    property bool pinned: false
    property bool maximized: visibility === Window.Maximized
    property bool fullscreen: visibility === Window.FullScreen
    property bool flush: maximized || fullscreen

    // The Electron app bundles SF Pro Display. FontLoader names can differ
    // between platforms, so the first loaded face supplies the family name.
    FontLoader { id: sfRegular; source: "qrc:/shared/fonts/SF-Pro-Display-Regular.otf" }
    FontLoader { id: sfMedium; source: "qrc:/shared/fonts/SF-Pro-Display-Medium.otf" }
    FontLoader { id: sfSemibold; source: "qrc:/shared/fonts/SF-Pro-Display-Semibold.otf" }
    FontLoader { id: sfBold; source: "qrc:/shared/fonts/SF-Pro-Display-Bold.otf" }
    FontLoader { id: sfHeavy; source: "qrc:/shared/fonts/SF-Pro-Display-Heavy.otf" }

    Theme {
        id: appTheme
        fontFamily: sfRegular.name.length > 0 ? sfRegular.name : "SF Pro Display"
    }

    Rectangle {
        id: shell
        anchors.fill: parent
        radius: mainWindow.flush ? 0 : appTheme.windowRadius
        clip: true
        color: "#000000"
        antialiasing: true

        Backdrop {
            anchors.fill: parent
            nowPlaying: playerBackend
            lyricsVisible: mainWindow.lyricsVisible
            theme: appTheme
        }

        PlayerColumn {
            id: playerColumn
            anchors.fill: parent
            nowPlaying: playerBackend
            theme: appTheme
            appWindow: mainWindow
            lyricsVisible: mainWindow.lyricsVisible
            z: 4
        }

        LyricsColumn {
            id: lyricsColumn
            x: Math.round(mainWindow.width * 0.5 + appTheme.lyricsLeftInset)
            y: appTheme.titlebarHeight
            width: Math.round(mainWindow.width * appTheme.lyricsWidthRatio)
            height: mainWindow.height - appTheme.titlebarHeight
            nowPlaying: playerBackend
            theme: appTheme
            windowWidth: mainWindow.width
            windowHeight: mainWindow.height
            opacity: mainWindow.lyricsVisible ? 1 : 0
            scale: mainWindow.lyricsVisible ? 1 : 0.95
            enabled: mainWindow.lyricsVisible
            z: 3

            Behavior on opacity {
                NumberAnimation {
                    duration: mainWindow.lyricsVisible ? appTheme.toggleDuration : appTheme.toggleDisableDuration
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: mainWindow.lyricsVisible ? appTheme.toggleDuration : appTheme.toggleDisableDuration
                    easing.type: Easing.OutCubic
                }
            }
        }

        LyricsPill {
            id: lyricsPill
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 8
            anchors.bottomMargin: 8
            windowHeight: mainWindow.height
            lyricsVisible: mainWindow.lyricsVisible
            theme: appTheme
            onToggleLyrics: mainWindow.lyricsVisible = !mainWindow.lyricsVisible
            z: 16
        }

        VolumePill {
            id: volumePill
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 8
            anchors.rightMargin: 8
            value: playerBackend.volume
            theme: appTheme
            onVolumeChanged: function (fraction) { playerBackend.setVolume(fraction) }
            z: 60
        }

        WindowChrome {
            anchors.fill: parent
            window: mainWindow
            appWindow: mainWindow
            theme: appTheme
            z: 50
        }

        ResizeHandles {
            anchors.fill: parent
            window: mainWindow
            z: 100
        }
    }
}
