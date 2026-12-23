import QtQuick

// The animated cover to play. When the song changes, the old one keeps playing until the
// new cover comes in (release()), instead of vanishing with the song.
Item {
    id: root

    required property var nowPlaying
    property string url: ""
    property string song: ""
    property bool leaving: false
    readonly property string providedUrl: animatedArtProvider ? animatedArtProvider.videoUrl : ""
    visible: false

    // Multiplies the video's opacity.
    property real fade: 1
    NumberAnimation {
        id: gone
        target: root
        property: "fade"
        to: 0
        duration: 420
        easing.type: Easing.InOutSine
        onFinished: {
            root.url = ""
            root.leaving = false
            root.fade = 1
        }
    }

    // Read when needed: a binding could still hold the last song at that moment.
    function currentSong() { return nowPlaying.title + "\n" + nowPlaying.artist }

    function sync() {
        if (providedUrl.length > 0) {
            gone.stop()
            leaving = false
            fade = 1
            limit.stop()
            url = providedUrl
            song = currentSong()
        } else if (url.length > 0 && !leaving) {
            if (song === currentSong())
                url = "" // switched off or removed
            else
                limit.restart()
        }
    }

    function release() {
        if (providedUrl.length > 0 || url.length === 0)
            return
        limit.stop()
        leaving = true
        gone.restart()
    }

    onProvidedUrlChanged: sync()
    Component.onCompleted: sync()

    Timer { id: limit; interval: 10000; onTriggered: root.release() }
}
