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
    readonly property var artists: week.artists || []
    // A lyric saved this week says more than the one that was replayed most.
    readonly property var line: {
        const clean = entry => !appSettings.explicitFilter || !appSettings.hasProfanity(entry.line)
        const saved = (favorites.revision, favorites.lyrics())
            .filter(entry => entry.at >= week.fromAt && entry.at < week.toAt)
            .map(entry => ({ title: entry.title, artist: entry.artist, cover: entry.cover, line: entry.text, count: 0 }))
        return saved.concat(week.lines || []).find(clean) || null
    }
    // Small facts, each only when there is something to tell.
    readonly property var facts: {
        const list = []
        const again = week.onRepeat
        if (week.streak >= 2)
            list.push({ value: week.streak + " days", label: "Listening streak" })
        if (week.dayPartShare >= 35)
            list.push({ value: week.dayPart, label: week.dayPartShare + "% of your listening" })
        if (again && again.count)
            list.push({ value: again.count + " times", label: again.day + "  ·  " + shownTitle(again) })
        if (week.newSongs > 0)
            list.push({ value: amount(week.newSongs, "new song", "new songs"), label: "Played for the first time" })
        if (week.favoritePlays > 0)
            list.push({ value: amount(week.favoritePlays, "play", "plays"), label: "Of your favorites" })
        return list.slice(0, 4)
    }
    // Against the week before; this week only up to the same moment.
    readonly property string change: {
        const before = week.minutesBefore || 0
        if (empty || before < 1)
            return ""
        const more = week.minutes - before
        const than = current ? "this time last week" : "the week before"
        if (Math.abs(more) < Math.max(3, before * 0.04))
            return "About the same as " + than
        return time(Math.abs(more)) + (more > 0 ? " more than " : " less than ") + than
    }
    property bool current: true // whether the week is still going on
    property int pickedDay: -1  // else the day with the most
    property real grown: 1      // the bars, when the card comes up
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

    component Cover: Item {
        id: coverItem
        property string source: ""
        property real radius: 8
        SmoothRect {
            anchors.fill: parent
            radius: coverItem.radius
            color: "#33ffffff"
            antialiasing: true
        }
        Image {
            anchors.fill: parent
            source: coverItem.source
            sourceSize: Qt.size(320, 320)
            smooth: true
            mipmap: true
            layer.enabled: status === Image.Ready
            layer.smooth: true
            layer.textureSize: Qt.size(Math.ceil(width * 4), Math.ceil(height * 4))
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                property vector2d size: Qt.vector2d(Math.max(1, coverItem.width), Math.max(1, coverItem.height))
                property real radius: coverItem.radius
                property real bleedProgress: 0
                property real fadeX: 0
                property real fadeStart: 0
            }
        }
    }
    component Star: Image {
        width: 12
        height: 12
        source: "qrc:/icons/sym-star.png"
        smooth: true
        mipmap: true
    }
    component Panel: SmoothRect {
        radius: 20
        color: "#1fffffff"
        antialiasing: true
    }

    Column {
        id: content
        x: 20
        y: 24
        width: parent.width - 40
        spacing: 12

        Column {
            x: 4
            width: parent.width - 8
            spacing: 2
            bottomPadding: 6
            Item {
                width: parent.width
                height: range.height
                DimWords { id: range; text: root.week.range || ""; font.weight: Font.DemiBold }
                DimWords { anchors.right: parent.right; text: "yourLyrics"; font.weight: Font.DemiBold }
            }
            Words {
                width: parent.width
                text: root.time(root.week.minutes || 0)
                font.pixelSize: 50
                font.weight: Font.Bold
                font.letterSpacing: -1.2
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 24
            }
            Words {
                width: parent.width
                visible: text.length > 0
                text: root.change
                font.weight: Font.DemiBold
            }
            DimWords {
                width: parent.width
                text: root.empty ? "No songs played" : root.amount(root.week.plays, "play", "plays") + "  ·  "
                    + root.amount(root.week.songCount, "song", "songs") + "  ·  "
                    + root.amount(root.week.artistCount, "artist", "artists")
            }
        }

        // Minutes a day. Pressing a day tells how long.
        Panel {
            width: parent.width
            height: 128
            visible: !root.empty
            Row {
                id: chart
                readonly property real most: Math.max(1, ...root.days.map(day => day.minutes))
                readonly property int best: root.days.findIndex(day => day.minutes >= most)
                readonly property int lit: root.pickedDay >= 0 ? root.pickedDay : best
                x: 10
                y: 12
                width: parent.width - 20
                height: parent.height - 22
                Repeater {
                    model: 7
                    Item {
                        id: day
                        required property int index
                        readonly property var about: root.days[index] || { name: "", minutes: 0 }
                        readonly property bool lit: index === chart.lit
                        width: chart.width / 7
                        height: chart.height
                        Rectangle {
                            id: bar
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: dayName.top
                            anchors.bottomMargin: 6
                            width: 26
                            height: Math.max(4, 62 * day.about.minutes / chart.most * root.grown)
                            radius: Math.min(8, height / 2)
                            color: "#ffffff"
                            opacity: day.lit ? 0.95 : day.about.minutes > 0 ? 0.4 : 0.18
                            antialiasing: true
                            Behavior on height { NumberAnimation { duration: 420; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                        }
                        Words {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: bar.top
                            anchors.bottomMargin: 3
                            visible: day.lit
                            text: {
                                const minutes = Math.round(day.about.minutes)
                                const rest = minutes % 60
                                return minutes < 60 ? minutes + "m" : Math.floor(minutes / 60) + "h" + (rest > 0 ? " " + rest + "m" : "")
                            }
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                        }
                        DimWords {
                            id: dayName
                            anchors.bottom: parent.bottom
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: day.about.name
                            font.pixelSize: 12
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.pickedDay = day.index
                        }
                    }
                }
            }
        }

        // The song of the week, and the ones after it.
        Panel {
            width: parent.width
            height: songList.height + 28
            visible: !root.empty
            Column {
                id: songList
                x: 14
                y: 14
                width: parent.width - 28
                spacing: 12
                Item {
                    id: first
                    readonly property var song: root.songs[0] || { title: "", artist: "", cover: "", count: 0 }
                    width: parent.width
                    height: 104
                    Cover { id: firstCover; width: 104; height: 104; radius: 14; source: first.song.cover }
                    Column {
                        anchors.left: firstCover.right
                        anchors.leftMargin: 14
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Row {
                            spacing: 5
                            DimWords { text: "Top song"; font.weight: Font.DemiBold }
                            Star { anchors.verticalCenter: parent.verticalCenter; visible: Boolean(first.song.favorite) }
                        }
                        Words {
                            width: parent.width
                            text: root.shownTitle(first.song)
                            font.pixelSize: 20
                            font.weight: Font.Bold
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                        }
                        DimWords { width: parent.width; text: root.shownArtist(first.song) }
                        DimWords { width: parent.width; text: root.amount(first.song.count, "play", "plays") }
                    }
                }
                Repeater {
                    model: root.songs.slice(1)
                    Item {
                        id: song
                        required property var modelData
                        required property int index
                        width: parent ? parent.width : 0
                        height: 40
                        Words {
                            id: rank
                            width: 20
                            anchors.verticalCenter: parent.verticalCenter
                            text: song.index + 2
                            font.weight: Font.Bold
                        }
                        Cover { id: songCover; anchors.left: rank.right; width: 40; height: 40; source: song.modelData.cover }
                        Column {
                            anchors.left: songCover.right
                            anchors.leftMargin: 12
                            anchors.right: plays.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Row {
                                width: parent.width
                                spacing: 5
                                Words {
                                    width: Math.min(implicitWidth, parent.width - (star.visible ? star.width + 5 : 0))
                                    text: root.shownTitle(song.modelData)
                                    font.weight: Font.DemiBold
                                }
                                Star { id: star; anchors.verticalCenter: parent.verticalCenter; visible: Boolean(song.modelData.favorite) }
                            }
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
        }

        Panel {
            width: parent.width
            height: 146
            visible: root.artists.length > 1
            DimWords { x: 14; y: 12; text: "Top artists"; font.weight: Font.DemiBold }
            Row {
                x: 8
                y: 36
                width: parent.width - 16
                Repeater {
                    model: root.artists
                    Column {
                        id: artist
                        required property var modelData
                        width: parent ? parent.width / root.artists.length : 0
                        spacing: 1
                        Cover {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 58
                            height: 58
                            radius: 29
                            source: artist.modelData.cover
                        }
                        Item { width: 1; height: 4 }
                        Words {
                            x: 4
                            width: parent.width - 8
                            horizontalAlignment: Text.AlignHCenter
                            text: root.shownArtist(artist.modelData)
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                        DimWords {
                            x: 4
                            width: parent.width - 8
                            horizontalAlignment: Text.AlignHCenter
                            text: root.time(artist.modelData.minutes)
                            font.pixelSize: 12
                        }
                    }
                }
            }
        }

        Flow {
            id: factGrid
            width: parent.width
            spacing: 12
            visible: !root.empty && root.facts.length > 0
            Repeater {
                model: root.facts
                Panel {
                    id: fact
                    required property var modelData
                    required property int index
                    // An odd one at the end takes the whole row.
                    readonly property bool alone: index === root.facts.length - 1 && index % 2 === 0
                    width: alone ? factGrid.width : Math.floor((factGrid.width - 12) / 2)
                    height: 68
                    Column {
                        x: 14
                        width: parent.width - 28
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        Words { width: parent.width; text: fact.modelData.value; font.pixelSize: 19; font.weight: Font.Bold }
                        DimWords { width: parent.width; text: fact.modelData.label; font.pixelSize: 12 }
                    }
                }
            }
        }

        Panel {
            width: parent.width
            height: quote.height + 28
            visible: root.line !== null
            Column {
                id: quote
                x: 14
                y: 14
                width: parent.width - 28
                spacing: 6
                DimWords {
                    text: root.line && root.line.count > 0 ? "Most replayed line" : "Saved lyric"
                    font.weight: Font.DemiBold
                }
                Words {
                    width: parent.width
                    text: root.line ? root.line.line : ""
                    textFormat: Text.PlainText
                    font.pixelSize: 20
                    font.weight: Font.Bold
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                }
                DimWords {
                    width: parent.width
                    text: root.line ? root.shownTitle(root.line)
                        + (root.line.count > 0 ? "  ·  " + root.amount(root.line.count, "time", "times") : "  ·  " + root.shownArtist(root.line)) : ""
                }
            }
        }
    }
}
