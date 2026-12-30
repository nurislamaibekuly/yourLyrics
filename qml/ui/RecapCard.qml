pragma ComponentBehavior: Bound

import QtQuick
import "../chrome"

// One week of listening on a card, the way it is shown and shared. Drawn at 360 points wide.
Item {
    id: root

    required property var theme
    // From playHistory.week().
    property var week: ({})
    readonly property var songs: week.songs || []
    readonly property var days: week.days || []
    readonly property var line: {
        const lines = (week.lines || []).filter(entry => !appSettings.explicitFilter || !appSettings.hasProfanity(entry.line))
        return lines.length > 0 ? lines[0] : null
    }
    readonly property string cover: (songs.find(song => song.cover.length > 0) || { cover: "" }).cover
    readonly property bool empty: songs.length === 0

    function shownTitle(song) { return (songFiles.namesRevision, songFiles.shownTitle(song.title, song.artist)) }
    function shownArtist(song) { return (songFiles.namesRevision, songFiles.shownArtist(song.title, song.artist)) }
    function amount(n, one, many) { return n + " " + (n === 1 ? one : many) }
    function time(minutes) {
        if (minutes < 60)
            return minutes + " min"
        const rest = minutes % 60
        return Math.floor(minutes / 60) + " hr" + (rest > 0 ? " " + rest + " min" : "")
    }

    implicitWidth: 360
    implicitHeight: content.y + content.implicitHeight + 24

    component Words: Text {
        color: "#ffffff"
        font.family: root.theme.fontFamily
        font.pixelSize: 15
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignLeft // Arabic too, beside its cover
    }
    component DimWords: FadedText {
        horizontalAlignment: Text.AlignLeft
        // Sharp in the shared picture, which is three times this size.
        layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * 3)), Math.max(1, Math.ceil(height * 3)))
        color: "#ffffff"
        opacity: 0.6
        font.family: root.theme.fontFamily
        font.pixelSize: 13
        elide: Text.ElideRight
    }

    // The player's backdrop in its portrait shape, in the colours of the song played most.
    // An empty week takes the song that is on.
    Item {
        anchors.fill: parent
        clip: true
        Loader {
            anchors.fill: parent
            active: root.visible
            sourceComponent: Backdrop {
                nowPlaying: ({ title: "week", artist: "", artwork: root.cover || playerBackend.artwork,
                               artworkPending: false, playing: true, lyrics: [] })
                theme: root.theme
                drivesLoudness: false
                alwaysExciting: true
                forcePortrait: true
                // Apple's blur is meant for a full window; at this size it would smear into one colour.
                blurRadius: 85 * height / 874
            }
        }
        // White words have to be readable on any cover.
        Rectangle { anchors.fill: parent; color: "#000000"; opacity: 0.18 }
    }

    Column {
        id: content
        x: 24
        y: 24
        width: parent.width - 48
        spacing: 22

        Column {
            width: parent.width
            spacing: 3
            DimWords { width: parent.width; text: root.week.range || "" }
            Words {
                width: parent.width
                text: root.time(root.week.minutes || 0)
                font.pixelSize: 44
                font.weight: Font.Bold
                font.letterSpacing: -0.8
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 24
            }
            DimWords {
                width: parent.width
                text: root.empty ? "No songs played" : root.amount(root.week.plays, "play", "plays") + "  ·  "
                    + root.amount(root.week.songCount, "song", "songs") + "  ·  "
                    + root.amount(root.week.artistCount, "artist", "artists")
            }
        }

        // Minutes a day.
        Row {
            id: chart
            readonly property real most: Math.max(1, ...root.days.map(day => day.minutes))
            width: parent.width
            height: 78
            visible: !root.empty
            Repeater {
                model: root.days
                Item {
                    id: day
                    required property var modelData
                    width: chart.width / 7
                    height: chart.height
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: dayName.top
                        anchors.bottomMargin: 6
                        width: 26
                        height: Math.max(4, 54 * day.modelData.minutes / chart.most)
                        radius: Math.min(7, height / 2)
                        color: "#ffffff"
                        opacity: day.modelData.minutes >= chart.most ? 0.95 : day.modelData.minutes > 0 ? 0.45 : 0.18
                        antialiasing: true
                    }
                    DimWords {
                        id: dayName
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: day.modelData.name
                        font.pixelSize: 12
                    }
                }
            }
        }

        Column {
            width: parent.width
            spacing: 10
            visible: !root.empty
            Words { text: "Most played"; font.weight: Font.Bold; font.pixelSize: 17 }
            Repeater {
                model: root.songs
                Item {
                    id: song
                    required property var modelData
                    width: parent ? parent.width : 0
                    height: 42
                    SmoothRect {
                        id: noCover
                        width: 42
                        height: 42
                        radius: 8
                        color: "#33ffffff"
                        antialiasing: true
                    }
                    Image {
                        id: art
                        anchors.fill: noCover
                        source: song.modelData.cover
                        sourceSize: Qt.size(320, 320)
                        smooth: true
                        mipmap: true
                        layer.enabled: status === Image.Ready
                        layer.smooth: true
                        layer.textureSize: Qt.size(168, 168)
                        layer.effect: ShaderEffect {
                            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                            fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                            property vector2d size: Qt.vector2d(42, 42)
                            property real radius: 8
                            property real bleedProgress: 0
                            property real fadeX: 0
                            property real fadeStart: 0
                        }
                    }
                    Column {
                        anchors.left: noCover.right
                        anchors.leftMargin: 12
                        anchors.right: plays.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        Words { width: parent.width; text: root.shownTitle(song.modelData); font.weight: Font.DemiBold }
                        DimWords { width: parent.width; text: root.shownArtist(song.modelData) }
                    }
                    DimWords {
                        id: plays
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.amount(song.modelData.count, "play", "plays")
                    }
                }
            }
        }

        Column {
            width: parent.width
            spacing: 6
            visible: root.line !== null
            Words { text: "Most replayed line"; font.weight: Font.Bold; font.pixelSize: 17 }
            Words {
                width: parent.width
                text: root.line ? root.line.line : ""
                font.pixelSize: 20
                font.weight: Font.Bold
                wrapMode: Text.Wrap
                maximumLineCount: 3
            }
            DimWords {
                width: parent.width
                text: root.line ? root.shownTitle(root.line) + "  ·  " + root.amount(root.line.count, "time", "times") : ""
            }
        }

        DimWords { text: "yourLyrics"; font.weight: Font.DemiBold; visible: !root.empty }
    }
}
