pragma ComponentBehavior: Bound

import QtQuick

// Port of src/renderer/ui/lyrics-sheet.js + styles.css (.lyrics-sheet):
// Source card, Credits group (Written by, Synced by, Uploaded by with profile
// links), and Actions group (Open lyrics file… + provider Discord community).
SheetView {
    id: root

    required property var nowPlaying
    required property var appWindow

    title: "Lyrics"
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
        const actionRows = [
            {
                label: "Open lyrics file…",
                tvValue: "",
                remoteAction: function () {
                    root.dismiss(0)
                    appSettings.pickLyricsFile()
                }
            }
        ]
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
            headingTitle: "Lyrics"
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
        for (let i = 0; i < creditsCol.children.length; ++i) {
            const row = creditsCol.children[i]
            if (row.clickable)
                rows.push(row)
        }
        rows.push(openFileRow)
        if (discordRow.visible)
            rows.push(discordRow)

        if (key === Qt.Key_Up || key === Qt.Key_Down || !remoteRow) {
            const index = rows.indexOf(remoteRow)
            const next = index < 0 ? 0 : clamp(index + (key === Qt.Key_Up ? -1 : 1), 0, rows.length - 1)
            remoteRow = rows[next]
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

    component RemoteOutline: Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        visible: root.remoteRow === parent
        color: "transparent"
        border.color: root.accentColor
        border.width: 2
        radius: 12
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

    Connections {
        target: appSettings
        function onLyricsFilePicked(url) {
            if (root.nowPlaying && url)
                root.nowPlaying.loadLocalLyricsFile(url)
        }
    }

    component ChevronIcon: Canvas {
        width: 13
        height: 16
        property color strokeColor: root.inkColor
        opacity: 0.3
        onStrokeColorChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = strokeColor
            ctx.lineWidth = 2.0
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            ctx.moveTo(4.2, 3.0)
            ctx.lineTo(9.4, 8.0)
            ctx.lineTo(4.2, 13.0)
            ctx.stroke()
        }
    }

    // Source card (.sheet-group.lyrics-sheet__source)
    Item {
        width: parent.width
        height: sourceCard.height + 18
        implicitHeight: height

        Rectangle {
            id: sourceCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: Math.max(80, sourceRow.implicitHeight + 36)
            implicitHeight: height
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Row {
                id: sourceRow
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: 14

                Rectangle {
                    width: 44
                    height: 44
                    radius: 12
                    color: root.isDark ? "#24787880" : "#1a787880"
                    anchors.verticalCenter: parent.verticalCenter

                    // Speech-bubble lyrics glyph
                    Canvas {
                        anchors.centerIn: parent
                        width: 27
                        height: 27
                        property color strokeColor: root.inkColor
                        onStrokeColorChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            const s = width / 24.0
                            ctx.save()
                            ctx.scale(s, s)
                            ctx.strokeStyle = strokeColor
                            ctx.lineWidth = 1.7
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(7, 5)
                            ctx.lineTo(17, 5)
                            ctx.arcTo(20, 5, 20, 8, 3)
                            ctx.lineTo(20, 15)
                            ctx.arcTo(20, 18, 17, 18, 3)
                            ctx.lineTo(12, 18)
                            ctx.lineTo(7, 22)
                            ctx.lineTo(7, 18)
                            ctx.arcTo(4, 18, 4, 15, 3)
                            ctx.lineTo(4, 8)
                            ctx.arcTo(4, 5, 7, 5, 3)
                            ctx.closePath()
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(8, 10)
                            ctx.lineTo(16, 10)
                            ctx.moveTo(8, 14)
                            ctx.lineTo(13, 14)
                            ctx.stroke()
                            ctx.restore()
                        }
                    }
                }

                Column {
                    width: parent.width - 58
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Text {
                        width: parent.width
                        text: root.isLocal ? "Lyrics file" : "Lyrics from"
                        color: root.inkColor
                        opacity: 0.55
                        font.family: root.theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Normal
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: root.sourceLabel
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.45
                        lineHeight: 1.25
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    // Credits section (.lyrics-sheet__section-title + .sheet-group.lyrics-sheet__credits)
    Text {
        visible: root.creditItems.length > 0
        width: parent.width
        height: visible ? implicitHeight : 0
        leftPadding: 36
        rightPadding: 36
        bottomPadding: 8
        text: "Credits"
        color: root.inkColor
        opacity: 0.55
        font.family: root.theme.fontFamily
        font.pixelSize: 13
        font.weight: Font.Normal
    }

    Item {
        visible: root.creditItems.length > 0
        width: parent.width
        height: visible ? (creditsCard.height + 18) : 0
        implicitHeight: height

        Rectangle {
            id: creditsCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: creditsCol.implicitHeight
            implicitHeight: height
            radius: 26
            color: root.groupBgColor
            clip: true
            antialiasing: true

            Column {
                id: creditsCol
                width: parent.width

                Repeater {
                    model: root.creditItems

                    delegate: Item {
                        id: creditRow
                        required property var modelData
                        required property int index
                        readonly property bool clickable: Boolean(modelData.url && modelData.url.length > 0)

                        width: creditsCol.width
                        height: Math.max(66, creditCopy.implicitHeight + 24)
                        implicitHeight: height

                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: creditRow.index === 0 ? 26 : 0
                            topRightRadius: creditRow.index === 0 ? 26 : 0
                            bottomLeftRadius: creditRow.index === root.creditItems.length - 1 ? 26 : 0
                            bottomRightRadius: creditRow.index === root.creditItems.length - 1 ? 26 : 0
                            color: root.isDark ? "#33787880" : "#26787880"
                            antialiasing: true
                            visible: creditRow.clickable && creditMouse.pressed
                        }

                        Rectangle {
                            visible: creditRow.index > 0
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 20
                            anchors.rightMargin: 20
                            height: 0.5
                            color: root.separatorColor
                        }

                        Column {
                            id: creditCopy
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: creditRow.clickable ? creditChevron.left : parent.right
                            anchors.leftMargin: 20
                            anchors.rightMargin: creditRow.clickable ? 18 : 20
                            spacing: 3

                            Text {
                                width: parent.width
                                text: creditRow.modelData.role
                                color: root.inkColor
                                opacity: 0.55
                                font.family: root.theme.fontFamily
                                font.pixelSize: 13
                                font.weight: Font.Normal
                            }

                            Text {
                                width: parent.width
                                text: creditRow.modelData.name
                                color: root.inkColor
                                font.family: root.theme.fontFamily
                                font.pixelSize: 17
                                font.weight: Font.Normal
                                font.letterSpacing: -0.34
                                lineHeight: 1.35
                                wrapMode: Text.Wrap
                            }
                        }

                        ChevronIcon {
                            id: creditChevron
                            visible: creditRow.clickable
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.right: parent.right
                            anchors.rightMargin: 20
                        }

                        function activate() {
                            root.dismiss(0)
                            Qt.openUrlExternally(modelData.url)
                        }

                        RemoteOutline {}

                        MouseArea {
                            id: creditMouse
                            anchors.fill: parent
                            enabled: creditRow.clickable
                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                            onClicked: creditRow.activate()
                        }
                    }
                }
            }
        }
    }

    // Wrong or missing lyrics: pick a source, or search under another name.
    // The choice is remembered for this song.
    Item {
        id: finder
        width: parent.width
        height: finderCard.height + 18
        implicitHeight: height

        property var choice: ({})
        function reload() {
            choice = root.nowPlaying.lyricsChoice()
            titleInput.text = choice.title || root.nowPlaying.title
            artistInput.text = choice.artist || root.nowPlaying.artist
        }
        function apply(sourceId) {
            const title = titleInput.text.trim()
            const artist = artistInput.text.trim()
            root.nowPlaying.chooseLyrics(sourceId,
                title === root.nowPlaying.title ? "" : title,
                artist === root.nowPlaying.artist ? "" : artist)
            choice = root.nowPlaying.lyricsChoice()
        }
        Component.onCompleted: reload()
        Connections {
            target: root
            function onSheetStateChanged() {
                if (root.sheetState === "open")
                    finder.reload()
            }
        }
        Connections {
            target: root.nowPlaying
            function onTrackChanged() { finder.reload() }
        }

        component SearchField: Rectangle {
            property alias text: input.text
            property string placeholder
            width: parent.width
            height: 40
            radius: 12
            color: root.isDark ? "#24787880" : "#1a787880"
            TextInput {
                id: input
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: root.inkColor
                font.family: root.theme.fontFamily
                font.pixelSize: 15
                onAccepted: finder.apply(finder.choice.source || "")
            }
            Text {
                anchors.fill: input
                verticalAlignment: Text.AlignVCenter
                visible: input.text.length === 0
                text: parent.placeholder
                color: root.inkColor
                opacity: 0.4
                font: input.font
            }
        }

        component Chip: Rectangle {
            property string label
            property bool selected: false
            signal picked()
            width: chipText.implicitWidth + 24
            height: 32
            radius: 16
            color: selected ? root.accentColor : (root.isDark ? "#3d787880" : "#1f787880")
            Text {
                id: chipText
                anchors.centerIn: parent
                text: parent.label
                color: parent.selected ? "#ffffff" : root.inkColor
                font.family: root.theme.fontFamily
                font.pixelSize: 13
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: parent.picked()
            }
        }

        Rectangle {
            id: finderCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: finderCol.implicitHeight + 28
            radius: 26
            color: root.groupBgColor

            Column {
                id: finderCol
                x: 14
                y: 14
                width: parent.width - 28
                spacing: 8

                SearchField { id: titleInput; placeholder: "Song title" }
                SearchField { id: artistInput; placeholder: "Artist" }

                Flow {
                    width: parent.width
                    spacing: 6
                    Chip {
                        label: "Automatic"
                        selected: !finder.choice.source
                        onPicked: finder.apply("")
                    }
                    Repeater {
                        model: root.nowPlaying.lyricsSources()
                        Chip {
                            required property var modelData
                            label: modelData.label
                            selected: finder.choice.source === modelData.id
                            onPicked: finder.apply(modelData.id)
                        }
                    }
                }
            }
        }
    }

    // Actions group (.sheet-group.lyrics-sheet__actions)
    Item {
        width: parent.width
        height: actionsCard.height + 18
        implicitHeight: height

        Rectangle {
            id: actionsCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            height: actionsCol.implicitHeight
            implicitHeight: height
            radius: 26
            color: root.groupBgColor
            clip: true
            antialiasing: true

            Column {
                id: actionsCol
                width: parent.width

                // Row 1: Open lyrics file…
                Item {
                    id: openFileRow
                    width: actionsCol.width
                    height: 54
                    implicitHeight: height

                    Rectangle {
                        anchors.fill: parent
                        topLeftRadius: 26
                        topRightRadius: 26
                        bottomLeftRadius: discordRow.visible ? 0 : 26
                        bottomRightRadius: discordRow.visible ? 0 : 26
                        color: root.isDark ? "#33787880" : "#26787880"
                        antialiasing: true
                        visible: openFileMouse.pressed
                    }

                    // Folder icon
                    Canvas {
                        id: folderIcon
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 20
                        width: 23
                        height: 23
                        property color strokeColor: root.inkColor
                        onStrokeColorChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            const s = width / 24.0
                            ctx.save()
                            ctx.scale(s, s)
                            ctx.strokeStyle = strokeColor
                            ctx.lineWidth = 1.7
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(3, 8)
                            ctx.lineTo(3, 6)
                            ctx.arcTo(3, 4, 5, 4, 2)
                            ctx.lineTo(10, 4)
                            ctx.lineTo(12, 7)
                            ctx.lineTo(19, 7)
                            ctx.arcTo(21, 7, 21, 9, 2)
                            ctx.lineTo(21, 10)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(3, 8)
                            ctx.lineTo(19, 8)
                            ctx.arcTo(21, 8, 21, 10, 2)
                            ctx.lineTo(19, 18)
                            ctx.arcTo(19, 20, 17, 20, 2)
                            ctx.lineTo(5, 20)
                            ctx.arcTo(3, 20, 3, 18, 2)
                            ctx.closePath()
                            ctx.stroke()
                            ctx.restore()
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: folderIcon.right
                        anchors.right: openFileChevron.left
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        text: "Open lyrics file…"
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.Normal
                        font.letterSpacing: -0.24
                        elide: Text.ElideRight
                    }

                    ChevronIcon {
                        id: openFileChevron
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 20
                    }

                    function activate() {
                        root.dismiss(0)
                        appSettings.pickLyricsFile()
                    }

                    RemoteOutline {}

                    MouseArea {
                        id: openFileMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: openFileRow.activate()
                    }
                }

                // Row 2: Provider Discord community (when available)
                Item {
                    id: discordRow
                    visible: root.discordName.length > 0 && root.discordUrl.length > 0
                    width: actionsCol.width
                    height: visible ? Math.max(54, discordCopy.implicitHeight + 26) : 0
                    implicitHeight: height

                    Rectangle {
                        anchors.fill: parent
                        topLeftRadius: 0
                        topRightRadius: 0
                        bottomLeftRadius: 26
                        bottomRightRadius: 26
                        color: root.isDark ? "#33787880" : "#26787880"
                        antialiasing: true
                        visible: discordMouse.pressed
                    }

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 57
                        anchors.rightMargin: 20
                        height: 0.5
                        color: root.separatorColor
                    }

                    // Community icon
                    Canvas {
                        id: communityIcon
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 20
                        width: 23
                        height: 23
                        property color strokeColor: root.inkColor
                        onStrokeColorChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            const s = width / 24.0
                            ctx.save()
                            ctx.scale(s, s)
                            ctx.strokeStyle = strokeColor
                            ctx.lineWidth = 1.7
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(4, 4)
                            ctx.lineTo(20, 4)
                            ctx.lineTo(20, 16)
                            ctx.lineTo(9, 16)
                            ctx.lineTo(4, 20)
                            ctx.closePath()
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(8, 8)
                            ctx.lineTo(16, 8)
                            ctx.moveTo(8, 12)
                            ctx.lineTo(13, 12)
                            ctx.stroke()
                            ctx.restore()
                        }
                    }

                    Column {
                        id: discordCopy
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: communityIcon.right
                        anchors.right: discordChevron.left
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 3

                        Text {
                            width: parent.width
                            text: root.discordName + " community"
                            color: root.inkColor
                            font.family: root.theme.fontFamily
                            font.pixelSize: 16
                            font.weight: Font.Normal
                            font.letterSpacing: -0.24
                            elide: Text.ElideRight
                        }

                        Text {
                            width: parent.width
                            text: "Join on Discord"
                            color: root.inkColor
                            opacity: 0.55
                            font.family: root.theme.fontFamily
                            font.pixelSize: 13
                            font.weight: Font.Normal
                            elide: Text.ElideRight
                        }
                    }

                    ChevronIcon {
                        id: discordChevron
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 20
                    }

                    function activate() {
                        root.dismiss(0)
                        Qt.openUrlExternally(root.discordUrl)
                    }

                    RemoteOutline {}

                    MouseArea {
                        id: discordMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: discordRow.activate()
                    }
                }
            }
        }
    }
}
