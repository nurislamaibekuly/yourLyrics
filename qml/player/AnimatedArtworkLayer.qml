pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import QtQuick.Window

// Loops a silent animated artwork video and fades in smoothly once the
// first decoded frame is ready (320ms crossfade).
Item {
    id: root

    property string videoUrl: ""
    property bool active: true
    property bool playing: true
    property bool extendedArtwork: false
    property real extendedMix: 0
    readonly property real frameAspect: videoOut.sourceRect.height > 0
        ? videoOut.sourceRect.width / videoOut.sourceRect.height : 1
    // Android destroys the Vulkan surface/scenegraph when the app is
    // backgrounded; release the decoder + video sink with it and reload on
    // resume so it never renders into a dead surface.
    readonly property bool appForeground: (Qt.platform.os === "android"
            ? Qt.application.state === Qt.ApplicationActive
            : (Qt.application.state !== Qt.ApplicationHidden && Qt.application.state !== Qt.ApplicationSuspended))
        && Window.window !== null && Window.window.visible
        && Window.window.visibility !== Window.Minimized

    function syncPlayback() {
        if (active && playing && appForeground && player.source.toString().length > 0) player.play()
        else player.pause()
    }
    onAppForegroundChanged: syncPlayback()
    onActiveChanged: syncPlayback()
    onPlayingChanged: syncPlayback()
    readonly property bool ready: videoUrl.length > 0
        && player.hasVideo
        && player.playbackState !== MediaPlayer.StoppedState
        && player.mediaStatus !== MediaPlayer.NoMedia
        && player.mediaStatus !== MediaPlayer.InvalidMedia

    MediaPlayer {
        id: player
        source: root.active && (Qt.platform.os !== "android" || root.appForeground) && root.videoUrl.length > 0 ? root.videoUrl : ""
        loops: MediaPlayer.Infinite
        autoPlay: true
        videoOutput: videoOut

        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia)
                root.syncPlayback()
        }
        onSourceChanged: {
            if (source.toString().length > 0)
                root.syncPlayback()
            else
                stop()
        }
        onErrorOccurred: function (err, errStr) {
            console.warn("[animated-art] playback error:", err, errStr)
            stop()
        }
    }

    VideoOutput {
        id: videoOut
        width: root.width
        height: root.extendedArtwork ? width / Math.max(0.01, root.frameAspect) : root.height
        visible: !root.extendedArtwork
        fillMode: VideoOutput.PreserveAspectCrop
        opacity: root.ready ? 1.0 : 0.0
        Behavior on opacity {
            NumberAnimation { duration: 320; easing.type: Easing.OutCubic }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.extendedArtwork
        sourceComponent: ExtendedArtwork {
            sourceItem: videoOut
            frameAspect: root.frameAspect
            wide: root.width > root.height
            compositionMix: root.extendedMix
            live: root.active && root.playing && root.appForeground
            opacity: root.ready ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        }
    }
}
