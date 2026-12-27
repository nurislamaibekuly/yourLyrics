import QtQuick
import QtQuick.Effects
import "../player"

// Top of the music app picker: the song that is showing right now.
Item {
    id: root

    required property var theme
    required property var nowPlaying
    property color ink: "#ffffff"
    readonly property string shownTitle: (songFiles.namesRevision, songFiles.shownTitle(nowPlaying.title, nowPlaying.artist))
    readonly property string shownArtist: (songFiles.namesRevision, songFiles.shownArtist(nowPlaying.title, nowPlaying.artist))

    Item {
        id: cover
        x: 22
        y: 10
        width: 56
        height: 56

        Image {
            id: picture
            anchors.fill: parent
            source: root.nowPlaying.artwork || "qrc:/shared/fallback.png"
            sourceSize: Qt.size(168, 168)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            smooth: true
            mipmap: true
            visible: false
        }
        SmoothRect {
            id: coverMask
            anchors.fill: parent
            radius: 9
            antialiasing: true
            visible: false
            layer.enabled: true
            layer.smooth: true
        }
        MultiEffect {
            anchors.fill: parent
            source: picture
            maskEnabled: true
            maskSource: coverMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }

    readonly property real textLeft: cover.x + cover.width + 12
    readonly property real textRight: root.width - 26 - bars.width - 18

    MarqueeLabel {
        inset: 12
        x: root.textLeft - inset
        y: root.shownArtist.length > 0 ? cover.y + 8 : cover.y + (cover.height - height) / 2
        width: root.textRight - root.textLeft + 2 * inset
        height: 20
        text: root.shownTitle
        changeKey: root.nowPlaying.title + "\n" + root.nowPlaying.artist
        fontFamily: root.theme.fontFamily
        pixelSize: 15
        weight: Font.DemiBold
        color: root.ink
    }
    FadedText {
        x: root.textLeft
        y: cover.y + 29
        width: root.textRight - root.textLeft
        text: root.shownArtist
        elide: Text.ElideRight
        color: root.ink
        opacity: 0.62
        font.family: root.theme.fontFamily
        font.pixelSize: 14
    }
    PlayingBars {
        id: bars
        anchors.right: parent.right
        anchors.rightMargin: 26
        y: cover.y + (cover.height - height) / 2
        height: 22
        color: root.ink
        opacity: 0.9
        playing: root.nowPlaying.playing
        listen: true
    }
}
