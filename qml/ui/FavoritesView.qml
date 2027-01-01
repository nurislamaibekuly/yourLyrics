pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

// The starred songs and lyrics. Pressing one plays it in the music app it was starred from,
// a lyric from where it is sung.
// Its own sheet from the player, and a page in Settings.
Item {
    id: root

    required property var sheet // the SheetView it is in
    property bool active: false
    // Taken when the list opens, so a song whose star is pressed stays to be starred again.
    property var rows: []
    property var lyricRows: []
    property bool showsLyrics: false
    readonly property var shownRows: showsLyrics ? lyricRows : rows
    property int current: -1 // for the remote
    property string problem: ""

    width: parent ? parent.width : 0
    implicitHeight: column.implicitHeight + 16

    onActiveChanged: {
        if (active) {
            rows = favorites.songs()
            lyricRows = favorites.lyrics()
            current = -1
            problem = ""
        }
    }
    Connections {
        target: favorites
        enabled: root.active
        function onPlayFailed(message) { root.problem = message }
        function onChanged() {
            // A cover or a new song arrived; the order of what is shown stays.
            const fresh = favorites.songs()
            const known = root.rows.map(row => {
                const now = fresh.find(song => song.title === row.title && song.artist === row.artist)
                return now && now.cover !== row.cover ? now : row
            })
            const added = fresh.filter(song => !root.rows.some(row => row.title === song.title && row.artist === song.artist))
            if (added.length > 0 || known.some((row, i) => row !== root.rows[i]))
                root.rows = added.concat(known)

            const now = favorites.lyrics()
            const same = (a, b) => a.title === b.title && a.artist === b.artist && a.text === b.text
            const kept = root.lyricRows.map(row => {
                const match = now.find(lyric => same(lyric, row))
                return match && match.cover !== row.cover ? match : row
            })
            const more = now.filter(lyric => !root.lyricRows.some(row => same(row, lyric)))
            if (more.length > 0 || kept.some((row, i) => row !== root.lyricRows[i]))
                root.lyricRows = more.concat(kept)
        }
    }

    function play(row) {
        problem = ""
        if (row.text)
            favorites.playLyric(row.title, row.artist, row.text)
        else
            favorites.play(row.title, row.artist)
    }

    function show(lyrics) {
        showsLyrics = lyrics
        current = -1
        problem = ""
    }

    function navigate(key, activate, repeat) {
        if (key === Qt.Key_Left || key === Qt.Key_Right)
            show(key === Qt.Key_Right)
        if (shownRows.length === 0)
            return
        if (key === Qt.Key_Down || key === Qt.Key_Up) {
            current = Math.max(0, Math.min(shownRows.length - 1, current + (key === Qt.Key_Down ? 1 : -1)))
            const item = (showsLyrics ? lyricList : list).itemAt(current)
            if (item)
                sheet.revealRow(item)
        } else if (activate && !repeat && current >= 0) {
            play(shownRows[current])
        }
    }

    Column {
        id: column
        x: 18
        width: parent.width - 36
        spacing: 12

        Item {
            width: parent.width
            height: 44
            // For the glass to bend.
            Rectangle {
                id: tabsBacking
                anchors.fill: parent
                anchors.margins: -24
                visible: false
                color: root.sheet.groupBgColor
            }
            GlassTabs {
                objectName: "favoriteTabs"
                anchors.fill: parent
                options: [{ label: "Songs", value: false }, { label: "Lyrics", value: true }]
                current: root.showsLyrics ? 1 : 0
                backdropSource: tabsBacking
                liquidGlass: root.sheet.liquidGlass
                dark: root.sheet.isDark
                glassAppearance: appSettings.glassAppearance
                fontFamily: root.sheet.theme.fontFamily
                fontSize: 15
                onPicked: function (value) { root.show(value) }
            }
        }

        FadedText {
            width: parent.width
            topPadding: 8
            visible: root.shownRows.length === 0 || root.problem.length > 0
            text: root.problem.length > 0 ? root.problem
                : root.showsLyrics ? "Hold a line while a song plays, then press the star. It shows up here, and pressing it plays the song from that line."
                : "Press the star beside a song's title and it shows up here."
            color: root.problem.length > 0 ? root.sheet.inkColor : Qt.alpha(root.sheet.inkColor, 0.6)
            font.family: root.sheet.theme.fontFamily
            font.pixelSize: 14
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }

        SmoothRect {
            width: parent.width
            height: songs.implicitHeight
            visible: !root.showsLyrics && root.rows.length > 0
            radius: 26
            color: root.sheet.groupBgColor
            antialiasing: true

            Column {
                id: songs
                width: parent.width
                topPadding: 6
                bottomPadding: 6
                Repeater {
                    id: list
                    model: root.rows
                    Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool starred: (favorites.revision, favorites.has(modelData.title, modelData.artist))
                        readonly property int plays: (playHistory.revision, playHistory.plays(modelData.title, modelData.artist))
                        width: songs.width
                        height: 60

                        SmoothRect {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            radius: 18
                            antialiasing: true
                            color: Qt.alpha(root.sheet.inkColor, rowMouse.pressed ? 0.12 : 0.07)
                            visible: rowMouse.containsMouse || rowMouse.pressed || root.current === row.index
                        }
                        SmoothRect {
                            id: noCover
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: 44
                            radius: 8
                            color: Qt.alpha(root.sheet.inkColor, 0.12)
                            antialiasing: true
                        }
                        Image {
                            anchors.fill: noCover
                            source: row.modelData.cover
                            sourceSize: Qt.size(176, 176)
                            asynchronous: true
                            smooth: true
                            mipmap: true
                            layer.enabled: status === Image.Ready
                            layer.smooth: true
                            layer.textureSize: Qt.size(176, 176)
                            layer.effect: ShaderEffect {
                                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                                property vector2d size: Qt.vector2d(44, 44)
                                property real radius: 8
                                property real bleedProgress: 0
                                property real fadeX: 0
                                property real fadeStart: 0
                            }
                        }
                        Column {
                            anchors.left: noCover.right
                            anchors.leftMargin: 12
                            anchors.right: starButton.left
                            anchors.rightMargin: 4
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Text {
                                width: parent.width
                                text: (songFiles.namesRevision, songFiles.shownTitle(row.modelData.title, row.modelData.artist))
                                textFormat: Text.PlainText
                                horizontalAlignment: Text.AlignLeft
                                color: root.sheet.inkColor
                                font.family: root.sheet.theme.fontFamily
                                font.pixelSize: 15
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            FadedText {
                                width: parent.width
                                text: (songFiles.namesRevision, songFiles.shownArtist(row.modelData.title, row.modelData.artist))
                                    + (row.plays > 0 ? "  ·  " + row.plays + (row.plays === 1 ? " play" : " plays") : "")
                                horizontalAlignment: Text.AlignLeft
                                color: Qt.alpha(root.sheet.inkColor, 0.6)
                                font.family: root.sheet.theme.fontFamily
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            id: rowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: "Play " + row.modelData.title
                            Accessible.onPressAction: root.play(row.modelData)
                            onClicked: root.play(row.modelData)
                        }
                        Item {
                            id: starButton
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            width: 44
                            height: parent.height
                            Accessible.role: Accessible.CheckBox
                            Accessible.name: "Favorite"
                            Accessible.checked: row.starred
                            Accessible.onPressAction: favorites.set(row.modelData.title, row.modelData.artist, !row.starred)
                            Image {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                source: row.starred ? "qrc:/icons/star-filled.svg" : "qrc:/icons/star.svg"
                                sourceSize: Qt.size(80, 80)
                                opacity: row.starred ? 1 : 0.5
                                layer.enabled: true
                                layer.smooth: true
                                layer.textureSize: Qt.size(80, 80)
                                layer.effect: MultiEffect { colorization: 1; colorizationColor: root.sheet.inkColor }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: favorites.set(row.modelData.title, row.modelData.artist, !row.starred)
                            }
                        }
                    }
                }
            }
        }

        SmoothRect {
            width: parent.width
            height: lyrics.implicitHeight
            visible: root.showsLyrics && root.lyricRows.length > 0
            radius: 26
            color: root.sheet.groupBgColor
            antialiasing: true

            Column {
                id: lyrics
                width: parent.width
                topPadding: 6
                bottomPadding: 6
                Repeater {
                    id: lyricList
                    model: root.lyricRows
                    Item {
                        id: lyric
                        required property var modelData
                        required property int index
                        readonly property bool starred: (favorites.revision, favorites.hasLyric(modelData.title, modelData.artist, modelData.text))
                        width: lyrics.width
                        height: lyricWords.height + 28

                        function toggle() { favorites.setLyric(modelData.title, modelData.artist, modelData.text, !starred) }

                        SmoothRect {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            radius: 18
                            antialiasing: true
                            color: Qt.alpha(root.sheet.inkColor, lyricMouse.pressed ? 0.12 : 0.07)
                            visible: lyricMouse.containsMouse || lyricMouse.pressed || root.current === lyric.index
                        }
                        Column {
                            id: lyricWords
                            x: 18
                            y: 14
                            width: lyricStar.x - x - 4
                            spacing: 8
                            Text {
                                width: parent.width
                                text: lyric.modelData.text
                                textFormat: Text.PlainText
                                color: root.sheet.inkColor
                                font.family: root.sheet.theme.fontFamily
                                font.pixelSize: 18
                                font.weight: Font.Bold
                                lineHeight: 1.12
                                wrapMode: Text.Wrap
                                maximumLineCount: 6
                                elide: Text.ElideRight
                            }
                            Row {
                                width: parent.width
                                spacing: 8
                                Image {
                                    id: lyricCover
                                    visible: status === Image.Ready
                                    width: 22
                                    height: 22
                                    source: lyric.modelData.cover
                                    sourceSize: Qt.size(88, 88)
                                    asynchronous: true
                                    smooth: true
                                    mipmap: true
                                    layer.enabled: status === Image.Ready
                                    layer.smooth: true
                                    layer.textureSize: Qt.size(88, 88)
                                    layer.effect: ShaderEffect {
                                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                        fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                                        property vector2d size: Qt.vector2d(22, 22)
                                        property real radius: 5
                                        property real bleedProgress: 0
                                        property real fadeX: 0
                                        property real fadeStart: 0
                                    }
                                }
                                FadedText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width - (lyricCover.visible ? 30 : 0)
                                    text: (songFiles.namesRevision, songFiles.shownTitle(lyric.modelData.title, lyric.modelData.artist)
                                        + "  ·  " + songFiles.shownArtist(lyric.modelData.title, lyric.modelData.artist))
                                    horizontalAlignment: Text.AlignLeft
                                    color: Qt.alpha(root.sheet.inkColor, 0.6)
                                    font.family: root.sheet.theme.fontFamily
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        MouseArea {
                            id: lyricMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: "Play from " + lyric.modelData.text
                            Accessible.onPressAction: root.play(lyric.modelData)
                            onClicked: root.play(lyric.modelData)
                        }
                        Item {
                            id: lyricStar
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            width: 44
                            height: 50
                            Accessible.role: Accessible.CheckBox
                            Accessible.name: "Saved"
                            Accessible.checked: lyric.starred
                            Accessible.onPressAction: lyric.toggle()
                            Image {
                                anchors.centerIn: parent
                                width: 20
                                height: 20
                                source: lyric.starred ? "qrc:/icons/star-filled.svg" : "qrc:/icons/star.svg"
                                sourceSize: Qt.size(80, 80)
                                opacity: lyric.starred ? 1 : 0.5
                                layer.enabled: true
                                layer.smooth: true
                                layer.textureSize: Qt.size(80, 80)
                                layer.effect: MultiEffect { colorization: 1; colorizationColor: root.sheet.inkColor }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: lyric.toggle()
                            }
                        }
                    }
                }
            }
        }
    }
}
