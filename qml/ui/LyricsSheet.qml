pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../player"
import "../solarium"

// The song playing: its cover and names, the person's own files for it, where its
// lyrics come from, and who made them.
SheetView {
    id: root

    required property var nowPlaying
    required property var appWindow
    required property var menuView

    title: "Lyrics & Artwork"
    maxWidth: 420
    grabber: true
    property bool tvPresentation: false
    fullScreenContent: tvPresentation ? televisionLyrics : null

    property var remoteRow: null

    onSheetStateChanged: {
        if (sheetState === "open") {
            tvPresentation = appWindow.effectiveUiStyle === "tvos"
        } else if (sheetState === "closed") {
            tvPresentation = false
            remoteRow = null
        }
    }

    Connections {
        target: root.appWindow
        function onActiveChanged() {
            const tvView = root.fullScreenItem
            if (!root.appWindow.active && tvView)
                tvView.cancelPress()
        }
        function onEffectiveUiStyleChanged() {
            if (root.isOpen && root.tvPresentation !== (root.appWindow.effectiveUiStyle === "tvos"))
                root.dismiss(0)
        }
    }

    readonly property var tvSections: {
        const sections = [
            {
                title: "Source",
                rows: [
                    {
                        label: isLocal ? "Lyrics file" : "Lyrics from",
                        tvValue: sourceLabel
                    }
                ]
            }
        ]
        if (creditItems.length > 0) {
            const creditRows = []
            for (let i = 0; i < creditItems.length; ++i) {
                const c = creditItems[i]
                const linkUrl = c.url || ""
                creditRows.push({
                    label: c.role,
                    tvValue: c.name,
                    remoteAction: linkUrl.length > 0 ? (function (u) {
                        return function () {
                            root.dismiss(0)
                            Qt.openUrlExternally(u)
                        }
                    })(linkUrl) : null
                })
            }
            sections.push({ title: "Credits", rows: creditRows })
        }
        const actionRows = [{
            label: "Resync lyrics",
            tvValue: "",
            remoteAction: function () { root.nowPlaying.refresh() }
        }]
        for (const file of ownFiles) {
            actionRows.push({
                label: file.label,
                tvValue: file.name,
                remoteAction: function () { root.pickFile(file.kind) }
            })
            if (file.name.length > 0) {
                actionRows.push({
                    label: file.removeLabel,
                    tvValue: "",
                    destructive: true,
                    remoteAction: function () { root.removeFile(file.kind) }
                })
            }
        }
        if (discordName.length > 0) {
            actionRows.push({
                label: discordName + " community",
                tvValue: "Join on Discord",
                remoteAction: function () {
                    root.dismiss(0)
                    if (root.discordUrl.length > 0)
                        Qt.openUrlExternally(root.discordUrl)
                }
            })
        }
        sections.push({ title: "Actions", rows: actionRows })
        return sections
    }

    Component {
        id: televisionLyrics
        TvSettingsView {
            theme: root.theme
            headingTitle: "Lyrics & Artwork"
            sections: root.tvSections
            onCloseRequested: root.dismiss(0)
        }
    }

    function navigate(key, accept, repeat) {
        const tvView = fullScreenItem
        if (tvView) {
            tvView.navigate(key, accept, Boolean(repeat))
            return
        }
        const rows = []
        for (let i = 0; i < ownFilesRepeater.count; ++i) {
            const tile = ownFilesRepeater.itemAt(i)
            rows.push(tile)
            if (tile.chosen)
                rows.push(tile.removeButton)
        }
        rows.push(sourceRow)
        for (let i = 0; i < creditsGroup.rowItems.length; ++i) {
            const row = creditsGroup.rowItems[i]
            if (row.clickable)
                rows.push(row)
        }
        if (communityRow.visible)
            rows.push(communityRow)

        if (key === Qt.Key_Up || key === Qt.Key_Down || !remoteRow) {
            const index = rows.indexOf(remoteRow)
            const next = index < 0 ? 0 : clamp(index + (key === Qt.Key_Up ? -1 : 1), 0, rows.length - 1)
            remoteRow = rows[next]
            revealRow(remoteRow)
        } else if ((key === Qt.Key_Left || key === Qt.Key_Right) && !accept) {
            // The file tiles sit side by side.
            const index = rows.indexOf(remoteRow)
            remoteRow = rows[clamp(index + (key === Qt.Key_Left ? -1 : 1), 0, rows.length - 1)]
            revealRow(remoteRow)
        } else if (accept && !repeat && rows.indexOf(remoteRow) >= 0) {
            remoteRow.activate()
        }
    }

    function releaseRemotePress() {
        const tvView = fullScreenItem
        if (tvView)
            tvView.releaseRemotePress()
    }

    function back() {
        const tvView = fullScreenItem
        if (!tvView || !tvView.back())
            dismiss(0)
    }

    component RemoteOutline: SmoothRect {
        anchors.fill: parent
        anchors.margins: 3
        visible: root.remoteRow === parent
        color: "transparent"
        border.color: root.accentColor
        border.width: 2
        radius: Math.min(22, height / 2)
    }

    readonly property bool isLocal: Boolean(nowPlaying && nowPlaying.lyricsLocal)
    readonly property string sourceLabel: (nowPlaying && nowPlaying.lyricsSource && nowPlaying.lyricsSource.length > 0)
        ? nowPlaying.lyricsSource
        : "No lyrics available"
    readonly property string writersText: (nowPlaying && nowPlaying.lyricsWriters) ? nowPlaying.lyricsWriters : ""
    readonly property string syncerText: (nowPlaying && nowPlaying.lyricsSyncer) ? nowPlaying.lyricsSyncer : ""
    readonly property string syncerUrl: (nowPlaying && nowPlaying.lyricsSyncerUrl) ? nowPlaying.lyricsSyncerUrl : ""
    readonly property string uploaderText: (nowPlaying && nowPlaying.lyricsUploader) ? nowPlaying.lyricsUploader : ""
    readonly property string uploaderUrl: (nowPlaying && nowPlaying.lyricsUploaderUrl) ? nowPlaying.lyricsUploaderUrl : ""
    readonly property string discordName: (!isLocal && nowPlaying && nowPlaying.lyricsDiscordName) ? nowPlaying.lyricsDiscordName : ""
    readonly property string discordUrl: (!isLocal && nowPlaying && nowPlaying.lyricsDiscordUrl) ? nowPlaying.lyricsDiscordUrl : ""

    readonly property var creditItems: {
        const list = []
        if (writersText.length > 0)
            list.push({ role: "Written by", name: writersText, url: "" })
        if (!isLocal && syncerText.length > 0)
            list.push({ role: "Synced by", name: syncerText, url: syncerUrl })
        if (!isLocal && uploaderText.length > 0)
            list.push({ role: "Uploaded by", name: uploaderText, url: uploaderUrl })
        return list
    }

    // The person's own files for this song.
    readonly property bool hasSong: nowPlaying && nowPlaying.title.length > 0
        && nowPlaying.title !== "No song playing" && nowPlaying.title !== "Enable Notification Access"
    readonly property var ownFiles: {
        songFiles.revision
        if (!hasSong)
            return []
        const list = [
            { kind: "lyrics", label: "Open lyrics file…", removeLabel: "Remove lyrics file",
              short: "Lyrics", symbol: "sym-file", tint: "#ff375f" },
            { kind: "artwork", label: "Choose artwork…", removeLabel: "Remove artwork",
              short: "Cover", symbol: "sym-artwork", tint: "#ff9500" }
        ]
        if (hasMultimedia)
            list.push({ kind: "animated", label: "Choose animated artwork…", removeLabel: "Remove animated artwork",
                        short: "Animated", symbol: "sym-motion", tint: "#5e5ce6" })
        for (const file of list)
            file.name = songFiles.nameOf(file.kind, nowPlaying.title, nowPlaying.artist)
        return list
    }
    readonly property bool hasOwnLyrics: ownFiles.length > 0 && ownFiles[0].name.length > 0
    function pickFile(kind) {
        const title = nowPlaying.title
        const artist = nowPlaying.artist
        dismiss(0)
        songFiles.pick(kind, title, artist)
    }
    function removeFile(kind) {
        songFiles.remove(kind, nowPlaying.title, nowPlaying.artist)
    }

    readonly property bool renamed: hasSong && songFiles.namesRevision >= 0
        && (songFiles.shownTitle(nowPlaying.title, nowPlaying.artist) !== nowPlaying.title
            || songFiles.shownArtist(nowPlaying.title, nowPlaying.artist) !== nowPlaying.artist)
    readonly property color fieldColor: isDark ? "#3d787880" : "#1f787880"

    component ChevronIcon: Canvas {
        width: 10
        height: 12
        property color strokeColor: root.inkColor
        opacity: 0.34
        onStrokeColorChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = strokeColor
            ctx.lineWidth = 1.7
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            ctx.moveTo(3, 2)
            ctx.lineTo(7.2, 6)
            ctx.lineTo(3, 10)
            ctx.stroke()
        }
    }

    component Label: FadedText {
        color: root.inkColor
        font.family: root.theme.fontFamily
        font.pixelSize: 16
        elide: Text.ElideRight
    }

    component Caption: Label {
        opacity: 0.55
        font.pixelSize: 13
    }

    // A row of a card: draws its own divider and press highlight.
    component SheetRow: Item {
        id: sheetRow
        property bool clickable: true
        property real leadIn: 20
        signal clicked()
        function activate() { clicked() }
        readonly property bool firstRow: y < 1
        readonly property bool lastRow: parent !== null && y + height > parent.height - 1
        width: parent ? parent.width : 0
        height: 60

        SmoothRect {
            anchors.fill: parent
            topLeftRadius: sheetRow.firstRow ? 26 : 0
            topRightRadius: topLeftRadius
            bottomLeftRadius: sheetRow.lastRow ? 26 : 0
            bottomRightRadius: bottomLeftRadius
            antialiasing: true
            color: root.isDark ? "#1fffffff" : "#14000000"
            visible: rowMouse.pressed
        }
        Rectangle {
            visible: !sheetRow.firstRow
            x: sheetRow.leadIn
            width: parent.width - x - 20
            height: 0.5
            color: root.separatorColor
        }
        MouseArea {
            id: rowMouse
            anchors.fill: parent
            enabled: sheetRow.clickable
            cursorShape: Qt.PointingHandCursor
            onClicked: sheetRow.clicked()
        }
        RemoteOutline {}
    }

    // The cover's colours glow behind the top of the sheet and fade as it scrolls.
    backgroundData: Item {
        width: parent ? parent.width : 0
        height: 330
        visible: root.sheetState !== "closed" && !root.fullScreen

        SmoothRect {
            id: glowMask
            anchors.fill: parent
            topLeftRadius: root.sheetRadius
            topRightRadius: root.sheetRadius
            antialiasing: true
            visible: false
            layer.enabled: true
            layer.smooth: true
            stops: Qt.vector4d(0, 0.35, 0.75, 1)
            color: "#ffffffff"
            color1: "#c8ffffff"
            color2: "#38ffffff"
            color3: "#00ffffff"
        }

        CoverImage {
            anchors.fill: parent
            source: root.nowPlaying ? root.nowPlaying.artwork : ""
            opacity: (root.isDark ? 0.62 : 0.5) * Math.max(0, Math.min(1, 1 - root.scrollOffset / 220))
            visible: opacity > 0
            layer.enabled: true
            layer.smooth: true
            // Small, so the blur reaches further.
            layer.textureSize: Qt.size(210, 165)
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: true
                blur: 1
                blurMax: 64
                blurMultiplier: 1.4
                saturation: 0.25
                maskEnabled: true
                maskSource: glowMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
        }
    }

    // Cover, title and artist. The names can be typed over; they are saved as typed.
    Item {
        id: names
        width: parent.width
        implicitHeight: heroColumn.implicitHeight + 22

        function reload() {
            shownTitleInput.text = root.hasSong
                ? songFiles.shownTitle(root.nowPlaying.title, root.nowPlaying.artist) : "Nothing playing"
            shownArtistInput.text = root.hasSong
                ? songFiles.shownArtist(root.nowPlaying.title, root.nowPlaying.artist) : ""
            shownTitleInput.cursorPosition = 0
            shownArtistInput.cursorPosition = 0
        }
        function save() {
            songFiles.setShownNames(shownTitleInput.text, shownArtistInput.text,
                                    root.nowPlaying.title, root.nowPlaying.artist)
        }
        Component.onCompleted: reload()
        Connections {
            target: root
            function onSheetStateChanged() {
                if (root.sheetState === "open")
                    names.reload()
                else {
                    shownTitleInput.focus = false
                    shownArtistInput.focus = false
                }
            }
        }
        // trackChanged also comes for things like pausing, which must not undo typing.
        readonly property string song: root.nowPlaying.title + "\n" + root.nowPlaying.artist
        onSongChanged: reload()

        component NameField: Item {
            id: nameField
            property alias text: nameInput.text
            property alias cursorPosition: nameInput.cursorPosition
            property alias pixelSize: nameInput.font.pixelSize
            property alias weight: nameInput.font.weight
            property string placeholder
            property real inkOpacity: 1
            signal edited()
            onFocusChanged: if (!focus) nameInput.focus = false

            anchors.horizontalCenter: parent.horizontalCenter
            width: root.clamp(measure.implicitWidth + 60, 150, parent.width - 48)
            height: nameInput.implicitHeight + 10

            Text {
                id: measure
                visible: false
                text: nameInput.text.length > 0 ? nameInput.text : nameField.placeholder
                font: nameInput.font
            }
            SmoothRect {
                anchors.fill: parent
                radius: 12
                color: root.fieldColor
                opacity: nameInput.activeFocus ? 1 : nameHover.hovered && root.hasSong ? 0.7 : 0
                Behavior on opacity { NumberAnimation { duration: 140 } }
            }
            TextInput {
                id: nameInput
                anchors.fill: parent
                anchors.leftMargin: 26
                anchors.rightMargin: 26
                enabled: root.hasSong
                horizontalAlignment: TextInput.AlignHCenter
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: root.inkColor
                opacity: nameField.inkOpacity
                selectionColor: root.accentColor
                font.family: root.theme.fontFamily
                onTextEdited: nameField.edited()
                onAccepted: focus = false
                // An emptied field goes back to what the player says.
                onActiveFocusChanged: if (!activeFocus) {
                    if (text.trim().length === 0)
                        names.reload()
                    cursorPosition = 0
                }

                FadedText {
                    anchors.fill: parent
                    visible: nameInput.text.length === 0
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: nameField.placeholder
                    color: root.inkColor
                    opacity: 0.4
                    font: nameInput.font
                    elide: Text.ElideRight
                }
            }
            Image {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 5
                width: 19
                height: 19
                visible: root.hasSong && !nameInput.activeFocus
                opacity: nameHover.hovered ? 0.9 : 0.45
                Behavior on opacity { NumberAnimation { duration: 140 } }
                source: "qrc:/icons/sym-pencil.png"
                mipmap: true
                layer.enabled: !root.isDark
                layer.effect: MultiEffect { brightness: -1 }
            }
            HoverHandler { id: nameHover }
        }

        Column {
            id: heroColumn
            width: parent.width

            Item {
                width: parent.width
                height: 164

                SoftShadow {
                    anchors.fill: cover
                    offsetY: 10
                    radius: 18
                    blur: 34
                    spread: 0
                    color: root.isDark ? "#80000000" : "#40000000"
                }
                SmoothRect {
                    id: coverMask
                    anchors.fill: cover
                    radius: 18
                    antialiasing: true
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                }
                CoverImage {
                    id: cover
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 152
                    height: 152
                    source: root.nowPlaying ? root.nowPlaying.artwork : ""
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: coverMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                }
            }

            NameField {
                id: shownTitleInput
                pixelSize: 21
                weight: Font.Bold
                placeholder: root.nowPlaying.title
                onEdited: names.save()
            }
            NameField {
                id: shownArtistInput
                visible: root.hasSong
                pixelSize: 16
                inkOpacity: 0.65
                placeholder: root.nowPlaying.artist
                onEdited: names.save()
            }
            Text {
                visible: root.renamed
                anchors.horizontalCenter: parent.horizontalCenter
                topPadding: 6
                text: "Use original names"
                color: Qt.alpha(root.inkColor, 0.85)
                font.underline: true
                font.family: root.theme.fontFamily
                font.pixelSize: 13
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        songFiles.setShownNames("", "", root.nowPlaying.title, root.nowPlaying.artist)
                        names.reload()
                    }
                }
            }
        }
    }

    // The person's own lyrics, cover and animated cover for this song.
    Row {
        id: tiles
        visible: root.hasSong
        x: 18
        width: parent.width - 36
        spacing: 10
        bottomPadding: 22

        Repeater {
            id: ownFilesRepeater
            model: root.ownFiles

            delegate: SmoothRect {
                id: tile
                required property var modelData
                required property int index
                readonly property bool chosen: modelData.name.length > 0
                readonly property alias removeButton: removeArea
                function activate() { root.pickFile(modelData.kind) }

                width: (tiles.width - tiles.spacing * (root.ownFiles.length - 1)) / root.ownFiles.length
                height: 112
                radius: 24
                antialiasing: true
                color: tileMouse.pressed ? Qt.tint(root.groupBgColor, root.isDark ? "#1fffffff" : "#14000000") : root.groupBgColor
                scale: tileMouse.pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                Accessible.role: Accessible.Button
                Accessible.name: modelData.label

                SymbolTile {
                    x: 14
                    y: 14
                    width: 32
                    height: 32
                    symbol: tile.modelData.symbol
                    tint: tile.modelData.tint
                }

                Column {
                    x: 14
                    width: parent.width - 26
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 13
                    spacing: 1
                    Label { width: parent.width; text: tile.modelData.short; font.pixelSize: 15; font.weight: Font.DemiBold }
                    Caption {
                        width: parent.width
                        text: tile.chosen ? tile.modelData.name : "Add your own"
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        elide: tile.chosen ? Text.ElideMiddle : Text.ElideRight
                    }
                }

                MouseArea {
                    id: tileMouse
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tile.activate()
                }
                RemoteOutline {}

                Image {
                    visible: !tile.chosen
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    y: 21
                    width: 18
                    height: 18
                    opacity: 0.4
                    source: "qrc:/icons/sym-plus.png"
                    mipmap: true
                    layer.enabled: !root.isDark
                    layer.effect: MultiEffect { brightness: -1 }
                }

                Item {
                    id: removeArea
                    visible: tile.chosen
                    anchors.right: parent.right
                    width: 48
                    height: 48
                    function activate() { root.removeFile(tile.modelData.kind) }
                    Accessible.role: Accessible.Button
                    Accessible.name: tile.modelData.removeLabel

                    SmoothRect {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 4
                        anchors.horizontalCenterOffset: -2
                        width: 24
                        height: 24
                        radius: 12
                        color: removeMouse.containsMouse ? (root.isDark ? "#ff453a" : "#ff3b30") : root.fieldColor
                        Behavior on color { ColorAnimation { duration: 120 } }
                        Image {
                            anchors.centerIn: parent
                            width: 9
                            height: 9
                            source: "qrc:/shared/icons/sf-xmark.svg"
                            sourceSize: Qt.size(27, 27)
                            layer.enabled: !root.isDark && !removeMouse.containsMouse
                            layer.effect: MultiEffect { colorization: 1; colorizationColor: root.inkColor }
                        }
                    }
                    RemoteOutline {}
                    MouseArea {
                        id: removeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: removeArea.activate()
                    }
                }
            }
        }
    }

    // Where the lyrics come from. Wrong or missing ones: pick another source, or search
    // under another name. The choice is remembered for this song.
    SheetGroup {
        id: finder
        sheet: root
        title: "Lyrics"

        property var choice: ({})
        property bool searchOpen: false
        readonly property var sources: [{ id: "", label: "Automatic" }]
            .concat(root.hasOwnLyrics ? [{ id: "file", label: "My file" }] : [])
            .concat(root.nowPlaying.lyricsSources())
        function reload() {
            choice = root.nowPlaying.lyricsChoice()
            titleInput.text = choice.title || root.nowPlaying.title
            artistInput.text = choice.artist || root.nowPlaying.artist
            searchOpen = Boolean(choice.title || choice.artist)
        }
        function apply(sourceId) {
            const title = titleInput.text.trim()
            const artist = artistInput.text.trim()
            root.nowPlaying.chooseLyrics(sourceId,
                title === root.nowPlaying.title ? "" : title,
                artist === root.nowPlaying.artist ? "" : artist)
            choice = root.nowPlaying.lyricsChoice()
        }
        // Searching is for finding lyrics online, so it leaves the person's own file.
        function search() {
            apply(choice.source === "file" ? "" : choice.source || "")
        }
        Component.onCompleted: reload()
        Connections {
            target: root
            function onSheetStateChanged() {
                if (root.sheetState === "open")
                    finder.reload()
            }
        }
        // trackChanged also comes for things like pausing, which must not undo typing.
        readonly property string song: names.song
        onSongChanged: reload()
        Connections {
            target: songFiles
            function onChanged(kind) { if (kind === "lyrics") finder.reload() }
        }

        component SearchField: SmoothRect {
            property alias text: input.text
            signal accepted()
            property string placeholder
            width: parent.width
            height: 40
            radius: 14
            color: root.fieldColor
            TextInput {
                id: input
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: root.inkColor
                selectionColor: root.accentColor
                font.family: root.theme.fontFamily
                font.pixelSize: 15
                onAccepted: parent.accepted()
            }
            FadedText {
                anchors.fill: input
                verticalAlignment: Text.AlignVCenter
                visible: input.text.length === 0
                text: parent.placeholder
                color: root.inkColor
                opacity: 0.4
                font: input.font
            }
        }

        SheetRow {
            id: sourceRow
            height: sourceCopy.implicitHeight + 30
            onClicked: {
                const items = finder.sources.map(source => ({
                    label: source.label,
                    onSelect: function () { finder.apply(source.id) }
                }))
                root.menuView.openAt(menuAnchor, items, "bottom-end", sourceChoice)
            }

            SymbolTile {
                x: 18
                anchors.verticalCenter: parent.verticalCenter
                width: 36
                height: 36
                symbol: root.isLocal ? "sym-file" : "sym-lyrics"
                tint: "#ff375f"
            }
            Column {
                id: sourceCopy
                anchors.verticalCenter: parent.verticalCenter
                x: 68
                width: sourceChoice.x - x - 12
                spacing: 1
                Caption {
                    width: parent.width
                    text: root.nowPlaying.lyricsLoading ? "Looking for lyrics" : root.isLocal ? "Your file" : "Lyrics from"
                }
                Label {
                    width: parent.width
                    text: root.nowPlaying.lyricsLoading ? "One moment…" : root.sourceLabel
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.3
                    wrapMode: Text.Wrap
                }
            }
            Label {
                id: sourceChoice
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: sourceArrow.left
                anchors.rightMargin: 7
                width: Math.min(implicitWidth, 130)
                opacity: 0.55
                font.pixelSize: 15
                text: {
                    const chosen = finder.sources.find(source => source.id === (finder.choice.source || ""))
                    // A source that already shows as the origin is not repeated.
                    return !chosen ? "" : chosen.label === root.sourceLabel ? "Chosen" : chosen.label
                }
            }
            ChevronIcon {
                id: sourceArrow
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 20
                rotation: 90
            }
            Item {
                id: menuAnchor
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 16
                width: 1
                height: 1
            }
        }

        SheetRow {
            height: 52
            onClicked: finder.searchOpen = !finder.searchOpen
            Label {
                anchors.verticalCenter: parent.verticalCenter
                x: 20
                text: "Search under another name"
            }
            ChevronIcon {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 20
                rotation: finder.searchOpen ? 90 : 0
                Behavior on rotation { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
            }
        }

        Item {
            width: parent.width
            height: finder.searchOpen ? searchColumn.implicitHeight + 18 : 0
            opacity: finder.searchOpen ? 1 : 0
            visible: height > 0
            clip: true
            Behavior on height { NumberAnimation { duration: 280; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 200 } }

            Column {
                id: searchColumn
                x: 18
                width: parent.width - 36
                spacing: 8
                SearchField { id: titleInput; placeholder: "Song title"; onAccepted: finder.search() }
                SearchField { id: artistInput; placeholder: "Artist"; onAccepted: finder.search() }
                Rectangle {
                    width: parent.width
                    height: 42
                    radius: 21
                    color: root.accentColor
                    opacity: searchMouse.pressed ? 0.7 : 1
                    Text {
                        anchors.centerIn: parent
                        text: "Search"
                        color: "#ffffff"
                        font.family: root.theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    MouseArea {
                        id: searchMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: finder.search()
                    }
                }
            }
        }

        SheetRow {
            height: 52
            clickable: !root.nowPlaying.lyricsLoading
            onClicked: root.nowPlaying.refresh()
            Label {
                anchors.verticalCenter: parent.verticalCenter
                x: 20
                text: root.nowPlaying.lyricsLoading ? "Looking for lyrics…" : "Resync lyrics"
            }
        }
    }

    Item { width: 1; height: 22; visible: creditsGroup.visible }

    SheetGroup {
        id: creditsGroup
        sheet: root
        title: "Credits"
        visible: root.creditItems.length > 0 || communityRow.shown

        Repeater {
            model: root.creditItems

            delegate: SheetRow {
                id: creditRow
                required property var modelData
                clickable: Boolean(modelData.url && modelData.url.length > 0)
                height: Math.max(60, creditCopy.implicitHeight + 22)
                onClicked: {
                    root.dismiss(0)
                    Qt.openUrlExternally(modelData.url)
                }

                Column {
                    id: creditCopy
                    anchors.verticalCenter: parent.verticalCenter
                    x: 20
                    width: parent.width - 40 - (creditRow.clickable ? 24 : 0)
                    spacing: 1
                    Caption { width: parent.width; text: creditRow.modelData.role }
                    Label { width: parent.width; text: creditRow.modelData.name; wrapMode: Text.Wrap }
                }
                ChevronIcon {
                    visible: creditRow.clickable
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 20
                }
            }
        }

        // The lyrics provider's Discord community.
        SheetRow {
            id: communityRow
            readonly property bool shown: root.discordName.length > 0 && root.discordUrl.length > 0
            visible: shown
            leadIn: 62
            onClicked: {
                root.dismiss(0)
                Qt.openUrlExternally(root.discordUrl)
            }
            SymbolTile {
                x: 18
                anchors.verticalCenter: parent.verticalCenter
                symbol: "sym-people"
                tint: "#5865f2"
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                x: 62
                width: parent.width - x - 44
                spacing: 1
                Label { width: parent.width; text: root.discordName + " community" }
                Caption { width: parent.width; text: "Join on Discord" }
            }
            ChevronIcon {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 20
            }
        }
    }

    Item { width: 1; height: 24 }
}
