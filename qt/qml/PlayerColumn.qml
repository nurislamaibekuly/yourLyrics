pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

Item {
    id: root

    required property var nowPlaying
    required property var theme
    required property var appWindow
    property bool lyricsVisible: true

    readonly property real vh: height / 100
    readonly property real artworkSize: height * theme.artworkRatio
    readonly property real artworkCenterX: width * theme.artworkCenterXRatio
    readonly property real artworkLeft: artworkCenterX - artworkSize / 2
    readonly property real artworkRight: artworkCenterX + artworkSize / 2
    readonly property real artworkTop: height * theme.artworkTopRatio
    readonly property real artworkRadius: height * theme.artifactRadiusRatio

    readonly property real titleSize: height * theme.titleSizeRatio
    readonly property real artistSize: height * theme.artistSizeRatio
    readonly property real timeSize: height * theme.timeSizeRatio

    readonly property real titleBaseline: height * theme.titleBaselineRatio
    readonly property real artistBaseline: height * theme.artistBaselineRatio
    readonly property real timeBaseline: height * theme.timeBaselineRatio

    readonly property real progressHeight: Math.max(4, height * theme.progressHeightRatio)
    readonly property real metadataSize: Math.max(19, height * 0.025)

    // The left third slides to the centre when the lyrics column is hidden.
    x: lyricsVisible ? 0 : width * 0.25
    Behavior on x {
        NumberAnimation { duration: root.theme.toggleDuration; easing.type: Easing.OutCubic }
    }

    Item {
        id: artworkGroup
        x: root.artworkLeft
        y: root.artworkTop
        width: root.artworkSize
        height: root.artworkSize

        scale: root.nowPlaying.playing ? 1.0 : 0.73
        Behavior on scale {
            NumberAnimation {
                duration: 760
                easing.type: Easing.OutBack
                easing.overshoot: 1.05
            }
        }

        Rectangle {
            id: artworkMask
            anchors.fill: parent
            radius: root.artworkRadius
            color: "#ffffff"
            visible: false
        }

        Image {
            id: cover
            anchors.fill: parent
            source: root.nowPlaying.artwork.length > 0
                    ? root.nowPlaying.artwork : "qrc:/shared/fallback.png"
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: true
            smooth: true

            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: artworkMask
                shadowEnabled: true
                shadowBlur: 0.9
                shadowOpacity: 0.50
                shadowVerticalOffset: 13
                shadowScale: 1.0
            }
        }
    }

    MarqueeLabel {
        x: root.artworkLeft
        y: root.titleBaseline - root.titleSize * 0.8554
        width: root.artworkSize
        height: Math.ceil(root.titleSize * 1.35)
        text: root.nowPlaying.title
        fontFamily: root.theme.fontFamily
        pixelSize: root.titleSize
        weight: Font.Medium
        color: "#ffffff"
    }

    MarqueeLabel {
        x: root.artworkLeft
        y: root.artistBaseline - root.artistSize * 0.8554
        width: root.artworkSize
        height: Math.ceil(root.artistSize * 1.35)
        text: root.nowPlaying.artist
        fontFamily: root.theme.fontFamily
        pixelSize: root.artistSize
        weight: Font.Normal
        color: "#66ffffff"
    }

    MetadataMenu {
        id: metadataMenu
        x: root.artworkRight - root.vh * 0.8 - width * 0.7
        y: (root.titleBaseline + root.artistBaseline) / 2 - height * 0.75
        buttonSize: root.metadataSize
        appWindow: root.appWindow
        theme: root.theme
        lyricsVisible: root.lyricsVisible
        onToggleLyrics: root.lyricsVisible = !root.lyricsVisible
        z: 12
    }

    ProgressBar {
        id: progressBar
        x: root.artworkLeft
        y: height * root.theme.progressTopRatio - (height - visualHeight) / 2
        width: root.artworkSize
        visualHeight: root.progressHeight
        theme: root.theme
        progress: root.nowPlaying.duration > 0
                  ? root.nowPlaying.position / root.nowPlaying.duration : 0
        onSeekRequested: function (fraction) {
            root.nowPlaying.seek(fraction * root.nowPlaying.duration)
        }
    }

    Text {
        x: root.artworkLeft
        y: root.timeBaseline - root.timeSize * 0.8554
        text: root.theme.formatTime(root.nowPlaying.position)
        color: "#26ffffff"
        font.family: root.theme.fontFamily
        font.pixelSize: root.timeSize
        font.weight: Font.Normal
        font.hintingPreference: Font.PreferNoHinting
        smooth: true
    }

    Text {
        x: root.artworkRight - implicitWidth
        y: root.timeBaseline - root.timeSize * 0.8554
        text: "-" + root.theme.formatTime(Math.max(0, root.nowPlaying.duration - root.nowPlaying.position))
        color: "#26ffffff"
        font.family: root.theme.fontFamily
        font.pixelSize: root.timeSize
        font.weight: Font.Normal
        font.hintingPreference: Font.PreferNoHinting
        smooth: true
    }

    TransportControls {
        x: root.artworkLeft
        y: root.height * (root.theme.timeBaselineRatio + 0.005)
        width: root.artworkSize
        windowHeight: root.height
        nowPlaying: root.nowPlaying
        theme: root.theme
    }
}
