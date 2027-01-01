pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../solarium"

// Settings: the player in miniature on top, showing every change as it is made, then what
// people change most, then categories that each open their own page. The rest is in Advanced.
SheetView {
    id: root

    required property var appWindow
    required property var menuView
    required property var alertView
    property Item backdropSource: null

    signal openRecapRequested()
    signal openFavoritesRequested()

    title: "Settings"
    maxWidth: 420
    grabber: true
    property bool tvPresentation: false
    fullScreenContent: tvPresentation ? televisionSettings : null

    // Every setting by category, for the TV layout. `value` is a function so that a changed
    // setting doesn't make the whole list again.
    readonly property var sections: {
        const titled = (...groups) => groups.map(group => ({ title: group.title, rows: rowsOf(group) }))
        const list = [
            { title: "Appearance", symbol: "sym-appearance", tint: "#5e5ce6", value: () => root.uiStyleLabel(appSettings.uiStyle),
              note: "Layout, theme, glass and size.",
              // tvOS only has the Sing button, which is under Sing & AutoMix.
              groups: [{ rows: [layoutRow, themeRow, glassRow, scaleRow] }]
                .concat(buttonsGroup.bare ? [] : [{ title: "Buttons", rows: rowsOf(buttonsGroup) }]) },
            { title: "Looks", symbol: "sym-looks", tint: "#ff2d55", value: () => root.lookLabel(),
              note: "Keep the way everything looks under a name, and switch between them.",
              groups: [{ rows: rowsOf(looksGroup) }] },
            { title: "Text", symbol: "sym-text", tint: "#0a84ff", value: () => root.fontLabel(appSettings.fontFamily), preview: true,
              note: "Font, weight, size and spacing.",
              groups: [{ rows: rowsOf(typeGroup, sizeGroup) }] },
            { title: "Lyrics", symbol: "sym-lyrics", tint: "#ff375f", value: () => root.styleLabel(), preview: true,
              note: "How lines look, move and keep time.",
              groups: [{ rows: [showLyricsRow, styleRow, lineByLineRow, seekRow] }]
                .concat(titled(effectsGroup, pronunciationGroup, explicitGroup, timingGroup)) },
            { title: "Lyrics Sources", symbol: "sym-sources", tint: "#30b35a", value: () => root.sourcesOn + " on",
              note: "Where lyrics come from. The first one that has the song wins.",
              groups: [{ rows: rowsOf(providerGroup, providerResetGroup) }] },
            { title: "Sing & AutoMix", symbol: "sf-music-mic", tint: "#bf5af2",
              note: "Turn the singer down, or blend songs into each other.",
              groups: [{ rows: [singRow, vocalsOnlyRow, singModelRow, mixRow] }] },
            { title: "Backdrop & Artwork", symbol: "sym-artwork", tint: "#ff9500",
              note: "What moves behind the lyrics, and what shows when you leave it alone.",
              groups: titled(backdropGroup, artworkGroup, ambientGroup) },
            { title: "Lights", symbol: "sym-lights", tint: "#ff9f0a", value: () => lightShow.deskOn || lightShow.roomOn ? "On" : "Off",
              note: "Lights that follow the song.",
              groups: titled(deskLightGroup, roomLightGroup) },
            { title: "Devices", symbol: "sym-devices", tint: "#0a84ff", value: () => deviceSync.code.length > 0 ? "On" : "Off",
              note: "The same song on your other screens.",
              groups: [{ rows: [createCodeRow, codeRow, leaveRow] }] },
            { title: "General", symbol: "sym-gear", tint: "#8e8e93",
              note: "Favorites, your week, window, storage and reset.",
              groups: [{ title: "Your music", rows: [favoritesRow, recapRow] }, { title: "Window", rows: [pinRow, miniRow] }].concat(root.canFloat ? [{ title: "Floating lyrics", rows: rowsOf(floatingGroup) }] : [], titled(historyGroup, cacheGroup), { title: "Reset", rows: rowsOf(resetGroup) }) },
            { title: "About", symbol: "sym-about", tint: "#636369", value: () => updateChecker.updateAvailable ? "Update available" : updateChecker.currentVersion,
              groups: [{ rows: aboutSectionRows }] }
        ]
        if (appSettings.developerMode)
            list.push({ title: "Developer Options", symbol: "sym-developer", tint: "#48484c", groups: [{ rows: rowsOf(developerGroup) }] })
        return list
    }

    function rowsOf(...groups) {
        const rows = []
        for (const group of groups) {
            for (let i = 0; i < group.rowItems.length; ++i)
                rows.push(group.rowItems[i])
        }
        return rows
    }

    // The rows on each page. "" is the front page.
    readonly property var pageRows: ({
        "": [layoutRow].concat(rowsOf(tiles, modelGroup, themeGroup, pagesGroup, aroundGroup, appGroup)),
        "text": rowsOf(typeGroup, sizeGroup),
        "lyrics": rowsOf(lyricsGroup, pronunciationGroup, explicitGroup),
        "artwork": rowsOf(backdropGroup, ambientGroup, artworkGroup),
        "liquidGlass": rowsOf(glassToggleGroup),
        "looks": rowsOf(looksGroup),
        "buttons": rowsOf(buttonsGroup),
        "font": [],
        "floating": rowsOf(floatingGroup),
        "recap": [],
        "favorites": [],
        "sources": rowsOf(providerGroup, providerResetGroup),
        "lights": rowsOf(deskLightGroup, roomLightGroup),
        "devices": rowsOf(syncGroup, syncServerGroup),
        "advanced": rowsOf(effectsGroup, timingGroup, windowGroup, historyGroup, cacheGroup, resetGroup),
        "about": rowsOf(aboutGroup),
        "developer": rowsOf(developerGroup)
    })

    // Moving around with a remote control, on the page being shown.
    readonly property var remoteRows: pageRows[showingSubPage ? activeSubPage : ""]
        .filter(row => row.remoteAction && !row.unsupported)
    property var remoteRow: null
    property var openedFromRow: null
    onShowingSubPageChanged: {
        if (!remoteRow)
            return
        if (showingSubPage) {
            openedFromRow = remoteRow
            remoteRow = remoteRows.length > 0 ? remoteRows[0] : openedFromRow
        } else {
            remoteRow = openedFromRow || remoteRows[0]
        }
    }

    onSheetStateChanged: {
        if (sheetState === "open") {
            tvPresentation = appWindow.effectiveUiStyle === "tvos"
            if (!tvPresentation && appWindow.isAndroidTv)
                remoteRow = remoteRows[0]
        } else if (sheetState === "closed") {
            tvPresentation = false
            remoteRow = null
            searchInput.text = ""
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

    function navigate(key, activate, repeat) {
        const tvView = fullScreenItem
        if (tvView) {
            tvView.navigate(key, activate, repeat)
            return
        }
        const songs = pageOpen("recap") ? recapView : pageOpen("favorites") ? favoritesView : null
        if (songs) {
            songs.navigate(key, activate, repeat)
            return
        }
        const index = remoteRows.indexOf(remoteRow)
        if (key === Qt.Key_Up || key === Qt.Key_Down) {
            const next = index < 0 ? 0
                : clamp(index + (key === Qt.Key_Up ? -1 : 1), 0, remoteRows.length - 1)
            remoteRow = remoteRows[next]
            revealRow(remoteRow)
        } else if (remoteRow) {
            const direction = key === Qt.Key_Left ? -1 : key === Qt.Key_Right ? 1 : 0
            if (direction && remoteRow.movePriority) {
                const moved = remoteRow.movePriority(direction)
                if (moved) {
                    remoteRow = moved
                    revealRow(moved)
                }
            } else if (direction && remoteRow.stepOption)
                remoteRow.stepOption(direction)
            else if (direction && remoteRow.adjust)
                remoteRow.adjust(direction)
            else if (!repeat && (activate || key === Qt.Key_Right))
                remoteRow.remoteAction()
        }
    }

    function releaseRemotePress() {
        const tvView = fullScreenItem
        if (tvView)
            tvView.releaseRemotePress()
    }

    function back() {
        const tvView = fullScreenItem
        if (!tvView && showingSubPage)
            popSubPage()
        else if (!tvView && searching)
            searchInput.text = ""
        else if (!tvView || !tvView.back())
            dismiss(0)
    }

    Component {
        id: televisionSettings
        TvSettingsView {
            enabled: !root.alertView.visible
            theme: root.theme
            sections: root.sections
            status: root.statusToast
            backdropSource: root.backdropSource
            onCloseRequested: root.dismiss(0)
        }
    }

    readonly property color dangerColor: root.isDark ? "#ff453a" : "#d70015"
    readonly property color sliderActiveColor: root.isDark ? "#0a84ff" : "#007aff"
    readonly property color sliderTrackColor: root.isDark ? "#5c787880" : "#38787880"
    property string statusToast: ""

    function showStatus(msg) {
        statusToast = msg
        statusTimer.restart()
    }

    Timer {
        id: statusTimer
        interval: 2200
        onTriggered: root.statusToast = ""
    }

    // --- Search ---

    readonly property var pageInfo: ({
        "": { title: "Settings", symbol: "sym-appearance", tint: "#8e8e93" },
        "liquidGlass": { title: "Liquid Glass", symbol: "sym-glass", tint: "#32ade6" },
        "looks": { title: "Looks", symbol: "sym-looks", tint: "#ff2d55" },
        "buttons": { title: "Buttons", symbol: "sym-buttons", tint: "#5e5ce6" },
        "floating": { title: "Floating Lyrics", symbol: "sym-lyrics", tint: "#bf5af2" },
        "recap": { title: "Your Week", symbol: "sym-recap", tint: "#af52de" },
        "favorites": { title: "Favorites", symbol: "sym-star", tint: "#ff375f" },
        "font": { title: "Font", symbol: "sym-text", tint: "#0a84ff" },
        "text": { title: "Text", symbol: "sym-text", tint: "#0a84ff" },
        "artwork": { title: "Backdrop & Artwork", symbol: "sym-artwork", tint: "#ff9500" },
        "lyrics": { title: "Lyrics", symbol: "sym-lyrics", tint: "#ff375f" },
        "sources": { title: "Lyrics Sources", symbol: "sym-sources", tint: "#30b35a" },
        "lights": { title: "Lights", symbol: "sym-lights", tint: "#ff9f0a" },
        "devices": { title: "Devices", symbol: "sym-devices", tint: "#0a84ff" },
        "advanced": { title: "Advanced", symbol: "sym-gear", tint: "#8e8e93" },
        "about": { title: "About", symbol: "sym-about", tint: "#636369" },
        "developer": { title: "Developer Options", symbol: "sym-developer", tint: "#48484c" }
    })
    readonly property bool searching: searchInput.text.trim().length > 0
    readonly property var searchResults: {
        const words = searchInput.text.trim().toLowerCase().split(/\s+/)
        const found = []
        if (words[0].length === 0)
            return found
        for (const page in pageRows) {
            if (page === "developer" && !appSettings.developerMode)
                continue
            for (const row of pageRows[page]) {
                if (!row.label || row.unsupported || row === developerRow && !appSettings.developerMode)
                    continue
                const text = (row.label + " " + (row.keywords || "") + " " + pageInfo[page].title).toLowerCase()
                if (words.every(word => text.includes(word)) && !found.some(other => other.label === row.label))
                    found.push({ page: page, row: row, label: row.label, own: row.label.toLowerCase().includes(words[0]) })
            }
        }
        // Settings whose own name matches come before those on a matching page.
        return found.filter(r => r.own).concat(found.filter(r => !r.own)).slice(0, 12)
    }

    property var flashedRow: null
    property real flash: 0
    SequentialAnimation {
        id: flashAnim
        // The page is laid out and slides in first.
        PauseAnimation { duration: 60 }
        ScriptAction { script: if (root.flashedRow) root.revealRow(root.flashedRow) }
        PauseAnimation { duration: 260 }
        NumberAnimation { target: root; property: "flash"; to: 1; duration: 180 }
        PauseAnimation { duration: 420 }
        NumberAnimation { target: root; property: "flash"; to: 0; duration: 700; easing.type: Easing.InOutSine }
    }
    function openResult(result) {
        searchInput.focus = false
        searchInput.text = ""
        if (result.page.length > 0) {
            openSubPage(result.page)
        } else if (result.row.opened) {
            result.row.opened()
            return
        }
        flash = 0
        flashedRow = result.row
        flashAnim.restart()
    }

    // --- Rows ---

    // Draws its own divider and press highlight, rounded where the card is.
    component SettingsRow: Item {
        id: settingsRow
        property string label: ""
        property string tvValue: ""
        // More words that find this row.
        property string keywords: ""
        property bool destructive: false
        // Not offered on this platform: left out of the TV list as well.
        property bool unsupported: false
        property string symbol: ""
        property color tint: "#8e8e93"
        property bool pressed: false
        readonly property real leadIn: symbol.length > 0 ? 62 : 20
        readonly property bool firstRow: y < 1
        readonly property bool lastRow: parent !== null && y + height > parent.height - 1
        signal remoteAction()

        width: parent ? parent.width : 0
        height: 52
        visible: !unsupported

        SmoothRect {
            anchors.fill: parent
            topLeftRadius: settingsRow.firstRow ? 26 : 0
            topRightRadius: topLeftRadius
            bottomLeftRadius: settingsRow.lastRow ? 26 : 0
            bottomRightRadius: bottomLeftRadius
            antialiasing: true
            color: settingsRow.pressed ? (root.isDark ? "#1fffffff" : "#14000000")
                : root.flashedRow === settingsRow ? Qt.alpha(root.accentColor, 0.24 * root.flash) : "transparent"
        }

        Rectangle {
            visible: !settingsRow.firstRow
            x: settingsRow.leadIn
            width: parent.width - x - 20
            height: 0.5
            color: root.separatorColor
        }

        SymbolTile {
            visible: settingsRow.symbol.length > 0
            x: 18
            anchors.verticalCenter: parent.verticalCenter
            symbol: settingsRow.symbol
            tint: settingsRow.tint
        }

        SmoothRect {
            anchors.fill: parent
            anchors.margins: 4
            z: 2
            visible: root.remoteRow === settingsRow
            color: "transparent"
            border.color: root.accentColor
            border.width: 2
            radius: 22
        }
    }

    component RowLabel: Text {
        color: root.inkColor
        font.family: root.theme.fontFamily
        font.pixelSize: 16
        elide: Text.ElideRight
    }

    component RowValue: FadedText {
        color: root.inkColor
        opacity: 0.55
        font.family: root.theme.fontFamily
        font.pixelSize: 15
    }

    component Chevron: Canvas {
        property bool down: false
        width: 10
        height: 12
        opacity: 0.34
        property color ink: root.inkColor
        onInkChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.strokeStyle = ink
            ctx.lineWidth = 1.7
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            if (down) {
                ctx.moveTo(2, 4.4)
                ctx.lineTo(5, 7.7)
                ctx.lineTo(8, 4.4)
            } else {
                ctx.moveTo(3, 2)
                ctx.lineTo(7.2, 6)
                ctx.lineTo(3, 10)
            }
            ctx.stroke()
        }
    }

    component SwitchRow: SettingsRow {
        id: switchRow
        property bool checked: false
        property real labelLeftInset: 0
        property real labelRightInset: 0
        property real labelOpacity: 1
        readonly property alias switchItem: sw
        signal toggled(bool next)
        tvValue: checked ? "On" : "Off"
        onRemoteAction: toggled(!checked)

        RowLabel {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: switchRow.leadIn + switchRow.labelLeftInset
            anchors.right: sw.left
            anchors.rightMargin: 12 + switchRow.labelRightInset
            text: switchRow.label
            opacity: switchRow.labelOpacity
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }

        LiquidGlassSwitch {
            id: sw
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
            checked: switchRow.checked
            liquidGlass: root.liquidGlass
            dark: root.isDark
            cardBgColor: root.groupBgColor
            onToggled: function (next) { switchRow.toggled(next) }
        }
    }

    component MenuRow: SettingsRow {
        id: mrow
        property string valueText: ""
        property var options: []
        signal picked(var value)
        tvValue: valueText
        pressed: menuMouse.pressed
        onRemoteAction: openMenu()

        // Left and right on a remote.
        function stepOption(by) {
            const at = options.findIndex(option => option.label === valueText)
            const next = root.clamp(at + by, 0, options.length - 1)
            if (next !== at && options.length > 0)
                picked(options[next].value)
        }

        Item {
            id: menuAnchor
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 16
            width: 1
            height: 1
        }

        RowLabel {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: mrow.leadIn
            anchors.right: valLabel.left
            anchors.rightMargin: 12
            text: mrow.label
        }

        RowValue {
            id: valLabel
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: menuChevron.left
            anchors.rightMargin: 7
            text: mrow.valueText
        }

        Chevron {
            id: menuChevron
            down: true
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
        }

        function openMenu() {
            if (!root.menuView || options.length === 0)
                return
            const items = options.map(opt => ({
                label: opt.label,
                checked: opt.label === mrow.valueText,
                onSelect: function () { mrow.picked(opt.value) }
            }))
            root.menuView.openAt(menuAnchor, items, "bottom-end", valLabel)
        }

        MouseArea {
            id: menuMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: mrow.openMenu()
        }
    }

    // Up to four short choices side by side, under their label; more go in a MenuRow. `options` and `picked` are
    // the same as a MenuRow's, which is how the TV layout shows it.
    component ChoiceRow: SettingsRow {
        id: crow
        property string valueText: ""
        property var options: []
        readonly property int current: Math.max(0, options.findIndex(option => option.label === valueText))
        signal picked(var value)
        tvValue: valueText
        onRemoteAction: stepOption(current < options.length - 1 ? 1 : -current)

        // Left and right on a remote.
        function stepOption(by) {
            const next = root.clamp(current + by, 0, options.length - 1)
            if (next !== current)
                picked(options[next].value)
        }

        height: 104

        RowLabel {
            y: 14
            x: crow.leadIn
            text: crow.label
        }

        // The card behind the glass, for it to bend.
        Rectangle {
            id: crowBacking
            anchors.fill: tabs
            anchors.margins: -24
            visible: false
            color: root.groupBgColor
        }

        GlassTabs {
            id: tabs
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 16
            anchors.rightMargin: 16
            anchors.bottomMargin: 14
            height: 44
            options: crow.options
            current: crow.current
            backdropSource: crowBacking
            liquidGlass: root.liquidGlass
            dark: root.isDark
            glassAppearance: appSettings.glassAppearance
            fontFamily: root.theme.fontFamily
            fontSize: 15
            onPicked: function (value) { crow.picked(value) }
        }
    }

    component SliderRow: SettingsRow {
        id: srow
        property real value: 0.5
        property real minValue: 0.0
        property real maxValue: 1.0
        property real stepSize: 0.01
        property string valueText: ""
        signal edited(real nextValue)
        tvValue: valueText.length > 0 ? valueText : Number(value.toFixed(2)).toString()

        function adjust(direction) {
            const step = Math.round((value - minValue) / stepSize) + direction
            edited(root.clamp(minValue + step * stepSize, minValue, maxValue))
        }

        height: 84

        RowLabel {
            y: 14
            x: srow.leadIn
            text: srow.label
        }

        RowValue {
            y: 15
            anchors.right: parent.right
            anchors.rightMargin: 20
            text: srow.valueText
        }

        LiquidGlassSlider {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 20
            anchors.rightMargin: 20
            anchors.bottomMargin: 13
            height: 28
            trackHeight: 6
            contractedWidth: 37
            contractedHeight: 24
            expandedWidth: 58
            expandedHeight: 38.333
            wheelEnabled: false
            value: srow.maxValue > srow.minValue
                ? (srow.value - srow.minValue) / (srow.maxValue - srow.minValue)
                : 0.0
            liquidGlass: root.liquidGlass
            dark: root.isDark
            cardBgColor: root.groupBgColor
            minimumTrackColor: root.sliderActiveColor
            maximumTrackColor: root.sliderTrackColor
            onMoved: function (frac) {
                const raw = srow.minValue + frac * (srow.maxValue - srow.minValue)
                const snapped = srow.stepSize > 0
                    ? Math.round((raw - srow.minValue) / srow.stepSize) * srow.stepSize + srow.minValue
                    : raw
                srow.edited(root.clamp(snapped, srow.minValue, srow.maxValue))
            }
        }
    }

    component ActionRow: SettingsRow {
        id: arow
        // Shown at the end instead of the arrow.
        property string valueText: ""
        signal triggered()
        pressed: arowMouse.pressed
        onRemoteAction: triggered()

        RowLabel {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: arow.leadIn
            anchors.right: arowValue.left
            anchors.rightMargin: 12
            text: arow.label
            color: arow.destructive ? root.dangerColor : root.inkColor
        }

        Chevron {
            visible: !arow.destructive && arow.valueText.length === 0
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
        }

        RowValue {
            id: arowValue
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
            width: text.length > 0 ? implicitWidth : 14
            text: arow.valueText
        }

        MouseArea {
            id: arowMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: arow.triggered()
        }
    }

    // A line of text to type in.
    component TextRow: SettingsRow {
        id: trow
        property string value: ""
        property string placeholder: ""
        property bool capitals: false
        signal committed(string text)
        signal editingEnded()
        function edit() {
            rowInput.forceActiveFocus()
            rowInput.selectAll()
        }
        tvValue: value
        onRemoteAction: rowInput.forceActiveFocus()
        onValueChanged: if (!rowInput.activeFocus) rowInput.text = value

        RowLabel {
            id: trowLabel
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: trow.leadIn
            text: trow.label
        }

        TextInput {
            id: rowInput
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: trowLabel.right
            anchors.leftMargin: 16
            anchors.right: parent.right
            anchors.rightMargin: 20
            height: parent.height
            verticalAlignment: TextInput.AlignVCenter
            horizontalAlignment: TextInput.AlignRight
            clip: true
            text: trow.value
            color: root.inkColor
            selectionColor: root.accentColor
            font.family: root.theme.fontFamily
            font.pixelSize: 15
            font.capitalization: trow.capitals ? Font.AllUppercase : Font.MixedCase
            inputMethodHints: Qt.ImhNoPredictiveText | (trow.capitals ? Qt.ImhPreferUppercase : Qt.ImhNoAutoUppercase)
            onAccepted: focus = false
            onActiveFocusChanged: {
                if (activeFocus)
                    return
                if (text.trim() !== trow.value)
                    trow.committed(text.trim())
                text = trow.value
                trow.editingEnded()
            }

            FadedText {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignRight
                visible: rowInput.text.length === 0
                text: trow.placeholder
                color: root.inkColor
                opacity: 0.4
                font.family: root.theme.fontFamily
                font.pixelSize: 15
                elide: Text.ElideRight
            }
        }
    }

    // Opens a page inside the sheet.
    component PageRow: SettingsRow {
        id: prow
        property string page: ""
        property string valueText: ""
        property bool badge: false
        signal opened()
        label: page.length > 0 ? root.pageInfo[page].title : ""
        symbol: page.length > 0 ? root.pageInfo[page].symbol : ""
        tint: page.length > 0 ? root.pageInfo[page].tint : "#8e8e93"
        tvValue: valueText
        height: 54
        pressed: prowMouse.pressed
        onRemoteAction: opened()
        onOpened: root.openSubPage(page)

        RowLabel {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: prow.leadIn
            anchors.right: prowValue.left
            anchors.rightMargin: 12
            text: prow.label
        }

        RowValue {
            id: prowValue
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: prowChevron.left
            anchors.rightMargin: 8
            text: prow.badge ? "" : prow.valueText
            width: prow.badge ? 22 : implicitWidth

            Rectangle {
                visible: prow.badge
                anchors.centerIn: parent
                width: 22
                height: 22
                radius: 11
                color: "#ff3b30"
                Text {
                    anchors.centerIn: parent
                    text: "1"
                    color: "#ffffff"
                    font.family: root.theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                }
            }
            opacity: prow.badge ? 1 : 0.55
        }

        Chevron {
            id: prowChevron
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
        }

        MouseArea {
            id: prowMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: prow.opened()
        }
    }

    component Group: SheetGroup { sheet: root }

    // The layouts side by side, each as a small drawing of itself. `options` and `picked` are
    // the same as a MenuRow's, which is how the TV layout shows it.
    component LayoutRow: Item {
        id: lrow
        readonly property string label: "Layout"
        readonly property string keywords: "style ui macos old sequoia ios ipados tvos"
        readonly property bool unsupported: false
        readonly property string tvValue: root.uiStyleLabel(root.appWindow.uiStyle)
        readonly property int current: options.findIndex(option => option.value === root.appWindow.uiStyle)
        // Where each one keeps its cover and its lyrics: [x, y, size] and [x, width], in tenths.
        readonly property var options: [
            { label: "Auto", value: "auto", w: 0, h: 0 },
            { label: "macOS", value: "macos", w: 44, h: 28, art: [4, 5, 13], words: [22, 18] },
            { label: "macOS (Old)", value: "macos_old", w: 44, h: 28, art: [0, 0, 28], words: [31, 10] },
            { label: "iOS", value: "ios", w: 19, h: 34, art: [3, 3, 5], words: [3, 13] },
            { label: "iPadOS", value: "ipados", w: 40, h: 30, art: [4, 6, 13], words: [21, 15] },
            { label: "tvOS", value: "tvos", w: 46, h: 26, art: [5, 5, 14], words: [25, 17] }
        ]
        signal remoteAction()
        onRemoteAction: stepOption(current < options.length - 1 ? 1 : -current)
        function picked(value) { root.appWindow.uiStyle = value }
        function stepOption(by) {
            const next = root.clamp(current + by, 0, options.length - 1)
            if (next !== current)
                picked(options[next].value)
        }
        implicitHeight: 78 + 16

        Row {
            id: layoutTiles
            width: parent.width
            spacing: 6
            Repeater {
                model: lrow.options
                Item {
                    id: tile
                    required property var modelData
                    required property int index
                    readonly property bool on: index === lrow.current
                    width: (layoutTiles.width - 30) / 6
                    height: 78
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: modelData.label
                    Accessible.checked: on
                    Accessible.onPressAction: lrow.picked(modelData.value)

                    SmoothRect {
                        width: parent.width
                        height: 56
                        radius: 16
                        color: tileMouse.pressed ? root.closeHoverColor : root.groupBgColor
                        border.width: tile.on ? 2 : 0
                        border.color: root.accentColor

                        Image {
                            visible: tile.modelData.w === 0
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            source: "qrc:/icons/sf-sparkle.png"
                            mipmap: true
                            opacity: root.isDark ? 0.9 : 0.75
                            layer.enabled: !root.isDark
                            layer.effect: MultiEffect { colorization: 1; brightness: -1; colorizationColor: "#000000" }
                        }
                        SmoothRect {
                            visible: tile.modelData.w > 0
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: tile.modelData.value === "tvos" ? -2 : 0
                            width: tile.modelData.w
                            height: tile.modelData.h
                            radius: tile.modelData.value === "ios" ? 5 : 4
                            color: tile.on ? "#4da3ff" : root.isDark ? "#76767c" : "#a9a9b2"
                            color1: tile.on ? "#0a6fe0" : root.isDark ? "#4c4c52" : "#85858e"
                            Behavior on color { ColorAnimation { duration: 200 } }

                            readonly property var art: tile.modelData.art || [0, 0, 0]
                            readonly property var words: tile.modelData.words || [0, 0]
                            SmoothRect {
                                x: parent.art[0]
                                y: parent.art[1]
                                width: parent.art[2]
                                height: width
                                radius: tile.modelData.value === "ios" ? 1.5 : tile.modelData.value === "macos_old" ? 4 : 2.5
                                color: "#d9ffffff"
                            }
                            Repeater {
                                model: 4
                                Rectangle {
                                    required property int index
                                    readonly property real start: tile.modelData.value === "ios" ? 12 : (tile.modelData.h - 17) / 2
                                    x: (tile.modelData.words || [0, 0])[0]
                                    y: start + index * 5
                                    width: (tile.modelData.words || [0, 0])[1] * [0.8, 1, 0.65, 0.9][index]
                                    height: 2
                                    radius: 1
                                    color: index === 1 ? "#ffffff" : "#80ffffff"
                                    antialiasing: true
                                }
                            }
                            Rectangle {
                                visible: tile.modelData.value === "tvos"
                                anchors.top: parent.bottom
                                anchors.topMargin: 2
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: 16
                                height: 2
                                radius: 1
                                color: parent.color1
                            }
                        }
                    }
                    Text {
                        y: 61
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: tile.modelData.label
                        color: tile.on ? root.accentColor : root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 12
                        font.weight: tile.on ? Font.DemiBold : Font.Medium
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 9
                    }
                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: lrow.picked(tile.modelData.value)
                    }
                }
            }
        }
        SmoothRect {
            anchors.fill: layoutTiles
            anchors.margins: -5
            visible: root.remoteRow === lrow || root.flashedRow === lrow && root.flash > 0
            color: "transparent"
            border.color: root.remoteRow === lrow ? root.accentColor : Qt.alpha(root.accentColor, root.flash)
            border.width: 2
            radius: 20
        }
    }

    // A switch as a tile, lit while it is on.
    component Tile: Item {
        id: ttile
        property string label: ""
        // Shorter, for the tile itself.
        property string name: label
        // Said instead of On or Off, which the colour shows too.
        property string detail: ""
        property string keywords: ""
        property string symbol: ""
        property color tint: "#8e8e93"
        property bool unsupported: false
        property bool checked: false
        readonly property string tvValue: checked ? "On" : "Off"
        signal toggled(bool next)
        signal remoteAction()
        onRemoteAction: toggled(!checked)

        visible: !unsupported
        width: parent ? parent.cell(ttile) : 0
        height: 64
        Accessible.role: Accessible.CheckBox
        Accessible.name: label
        Accessible.checked: checked
        Accessible.onPressAction: toggled(!checked)

        SmoothRect {
            anchors.fill: parent
            radius: 22
            color: tMouse.pressed ? root.closeHoverColor : root.groupBgColor
            border.width: root.remoteRow === ttile || root.flashedRow === ttile && root.flash > 0 ? 2 : 0
            border.color: root.remoteRow === ttile ? root.accentColor : Qt.alpha(root.accentColor, root.flash)
        }
        Rectangle {
            id: disc
            x: 13
            anchors.verticalCenter: parent.verticalCenter
            width: 38
            height: 38
            radius: 19
            antialiasing: true
            color: ttile.checked ? ttile.tint : root.isDark ? "#52787880" : "#b0b0b7"
            Behavior on color { ColorAnimation { duration: 200 } }
            Image {
                anchors.centerIn: parent
                width: 22
                height: 22
                source: ttile.symbol.length > 0 ? "qrc:/icons/" + ttile.symbol + ".png" : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }
        }
        Column {
            anchors.left: disc.right
            anchors.leftMargin: 11
            anchors.right: parent.right
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            RowLabel { width: parent.width; text: ttile.name; font.pixelSize: 15; font.weight: Font.DemiBold }
            RowValue {
                width: parent.width
                text: ttile.detail.length > 0 ? ttile.detail : ttile.tvValue
                font.pixelSize: 13
                elide: Text.ElideRight
            }
        }
        MouseArea {
            id: tMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: ttile.toggled(!ttile.checked)
        }
    }

    component Page: Column {
        property string page: ""
        width: parent ? parent.width : 0
        visible: root.activeSubPage === page
        spacing: 24
        bottomPadding: 24
    }

    // --- Values ---

    readonly property var uiScaleOptions: [0.9, 1.0, 1.1, 1.25, 1.5].map(v => ({
        label: Math.round(v * 100) + "%",
        value: v
    }))

    readonly property var glassPresetOptions: [
        { label: "Off", value: -1 },
        { label: "0%", value: 0.0 },
        { label: "50%", value: 0.5 },
        { label: "100%", value: 1.0 }
    ]

    property string activeSubPage: "text"

    // Tapping the version seven times turns on Developer options.
    property int versionTaps: 0
    Timer {
        id: versionTapTimer
        interval: 2000
        onTriggered: root.versionTaps = 0
    }
    function tapVersion() {
        if (appSettings.developerMode) {
            showStatus("Developer options are already on")
            return
        }
        versionTaps += 1
        versionTapTimer.restart()
        const left = 7 - versionTaps
        if (left <= 0) {
            versionTaps = 0
            appSettings.developerMode = true
            showStatus("Developer options are on")
        } else if (versionTaps >= 3) {
            showStatus(left + (left === 1 ? " more tap" : " more taps") + " to turn on developer options")
        }
    }

    readonly property var backdropMeshOptions: [
        { label: "Random", value: -1 },
        { label: "Mesh 1", value: 0 },
        { label: "Mesh 2", value: 1 },
        { label: "Mesh 3", value: 2 },
        { label: "Mesh 4", value: 3 },
        { label: "Mesh 5", value: 4 }
    ]
    function backdropMeshLabel() {
        return backdropMeshOptions[appSettings.backdropMesh + 1].label
    }

    DebugInfo {
        id: debugInfo
        appVersion: updateChecker.currentVersion
    }

    // 0 on the Text page, 1 on the fonts that open from it.
    property real fontSlide: 0
    property bool fontsWanted: false
    readonly property string ownFont: appSettings.fontFamily.startsWith("family:") ? appSettings.fontFamily.slice(7) : ""
    NumberAnimation {
        id: fontSlideAnim
        target: root
        property: "fontSlide"
        duration: 340
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
    }
    function slideFonts(to) {
        fontSlideAnim.stop()
        fontSlideAnim.to = to
        fontSlideAnim.start()
    }
    function openFontPage() {
        fontSearch.text = ""
        fontsWanted = true
        openSubPage("font")
        subPageAbove = function () {
            fontSearch.focus = false
            root.openSubPage("text")
            root.slideFonts(0)
        }
        fontList.positionViewAtIndex(Math.max(0, fontList.model.indexOf(ownFont)), ListView.Center)
        slideFonts(1)
    }

    readonly property int buttonsHidden: {
        const layout = appWindow.effectiveUiStyle
        const phone = layout === "ios" || layout === "phone_landscape"
        return (layout === "tvos" ? 0 : Number(!appSettings.starShown) + Number(!appSettings.volumeShown) + Number(!appSettings.airplayShown))
            + Number(phone && !appSettings.queueShown) + Number(singMode.available && !appSettings.singButton)
    }

    readonly property bool canFloat: wallpaperHost.supported && Qt.platform.os !== "android" && Qt.platform.os !== "ios"
    readonly property bool placingFloatingLyrics: pageOpen("floating") || (isOpen && fullScreen)

    // The TV has its own pages, and shows these two in a sheet above them.
    function pageOpen(page) { return isOpen && !fullScreen && showingSubPage && activeSubPage === page }

    // An update was found. Its card is at the top of About, where it was asked for.
    function showUpdate() {
        const tvView = fullScreenItem
        if (pageOpen("about"))
            revealRow(settingsUpdateCard)
        else if (tvView && tvView.depth === 1 && tvView.openTitle === "About")
            tvView.activeList.start()
        else
            showStatus("yourLyrics " + updateChecker.version + " is available in About")
    }

    function openSubPage(page) {
        if (fullScreen) {
            if (page === "recap")
                openRecapRequested()
            else if (page === "favorites")
                openFavoritesRequested()
            return
        }
        // From the front page, Text opens as itself.
        if (!showingSubPage) {
            fontSlideAnim.stop()
            fontSlide = 0
        }
        activeSubPage = page
        if (page === "liquidGlass")
            previewFeed.contentY = previewFeed.initialScrollY
        root.pushSubPage(pageInfo[page].title)
    }

    function scaleLabel(v) {
        return Math.round(v * 100) + "%"
    }

    function glassAppearanceLabel() {
        if (!root.appWindow.liquidGlass)
            return "Off"
        return Math.round(appSettings.glassAppearance * 100) + "%"
    }

    function styleLabel() {
        return appSettings.lyricsStyle === "ios" ? "iOS 27"
            : appSettings.lyricsStyle === "macos" ? "macOS 27"
            : appSettings.lyricsStyle === "macos15" ? "macOS 15"
            : appSettings.lyricsStyle === "tvos" ? "tvOS 27" : "Automatic"
    }

    function lookLabel() {
        const look = appSettings.looks.find(entry => entry.id === appSettings.currentLook)
        return look ? look.name : ""
    }

    // Named after its layout, until it is renamed.
    function saveLook() {
        const id = appSettings.saveLook(uiStyleLabel(appSettings.uiStyle))
        showStatus("Saved as " + appSettings.looks.find(entry => entry.id === id).name)
    }

    function addSharedLook() {
        const id = appSettings.addLookCode(appSettings.clipboardText())
        const look = appSettings.looks.find(entry => entry.id === id)
        if (!look) {
            alertView.open({
                title: "No Look to Paste",
                message: "Copy the whole code someone sent you, then try again.",
                actions: [{ text: "OK", style: "cancel" }]
            })
            return
        }
        const font = appSettings.missingFont(id)
        alertView.confirm("Use " + look.name + " Now?", "It's in your looks. "
            + (font.length > 0 ? "It asks for the font " + font + ", which isn't on this device, so you'll see SF Pro. " : "")
            + "Settings you haven't saved as a look will change.", {
            confirmText: "Use Look",
            cancelText: "Not Now",
            onConfirm: function () { appSettings.applyLook(id) }
        })
    }

    function lookPicked(what, look) {
        if (what === "use") {
            appSettings.applyLook(look.id)
        } else if (what === "update") {
            appSettings.updateLook(look.id)
            showStatus(look.name + " updated")
        } else if (what === "share") {
            appSettings.copyToClipboard(appSettings.lookCode(look.id))
            showStatus("Code copied")
        } else if (what === "rename") {
            renameRow.value = look.name
            renameRow.look = look.id
            renameRow.edit()
        } else if (what === "delete") {
            alertView.confirm("Delete " + look.name + "?", "Your settings stay the way they are now.", {
                confirmText: "Delete Look",
                cancelText: "Cancel",
                destructive: true,
                onConfirm: function () { appSettings.removeLook(look.id) }
            })
        }
    }

    readonly property int sourcesOn: appSettings.lyricsProviders.filter(p => p.enabled).length

    function uiStyleLabel(id) {
        switch (id) {
        case "auto": return "Auto"
        case "ios": return "iOS"
        case "ipados": return "iPadOS"
        case "tvos": return "tvOS"
        case "macos_old": return "macOS (Old)"
        default: return "macOS"
        }
    }

    function fontLabel(id) {
        switch (id) {
        case "system": return "System"
        case "rounded": return "Rounded"
        case "serif": return "Serif"
        case "mono": return "Mono"
        default: return ownFont.length > 0 && id === appSettings.fontFamily ? ownFont : "SF Pro"
        }
    }

    function weightLabel(w) {
        if (w <= 450) return "Regular"
        if (w <= 550) return "Medium"
        if (w <= 750) return "Bold"
        return "Heavy"
    }

    function caseLabel(c) {
        if (c === "uppercase") return "UPPERCASE"
        if (c === "lowercase") return "lowercase"
        return "Original"
    }

    function formatOffset(ms) {
        const sec = (ms / 1000.0).toFixed(2)
        return (ms > 0 ? "+" : "") + sec + "s"
    }

    // --- Front page ---

    // The player as it is set up now, with the song that is on. A phone is cut off at the
    // bottom, or it would be too small to see.
    Item {
        width: parent.width
        implicitHeight: 250 + 16
        visible: !root.searching

        SmoothRect {
            id: heroMask
            anchors.fill: hero
            radius: 30
            visible: false
            layer.enabled: true
            layer.smooth: true
        }
        Item {
            id: hero
            x: 18
            width: parent.width - 36
            height: 250
            layer.enabled: true
            layer.smooth: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: heroMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            Rectangle { anchors.fill: parent; color: root.groupBgColor }
            ShaderEffectSource {
                anchors.fill: parent
                visible: root.backdropSource !== null
                sourceItem: root.backdropSource
                live: root.isOpen && !root.fullScreen
                opacity: root.isDark ? 0.55 : 0.4
            }
            SetupPreview {
                id: heroPreview
                readonly property bool phone: uiStyle === "ios"
                x: 20
                y: phone ? 24 : 20
                width: parent.width - 40
                height: phone ? 440 : parent.height - 40
                theme: root.theme
                uiStyle: root.appWindow.effectiveUiStyle
                dark: root.isDark
                liquidGlass: root.liquidGlass
                glassAppearance: appSettings.glassAppearance
                fontWeight: appSettings.lyricsWeight
                lineBlur: appSettings.lineBlur
                lineScale: appSettings.lineScale
                animatedCovers: appSettings.animatedCovers
                bleedArtwork: appSettings.bleedArtwork
                backdropPulse: appSettings.backdropPulse
                artwork: playerBackend.artwork || "qrc:/shared/preview/rainbow.jpg"
                running: root.sheetState === "open" && !root.fullScreen && !root.showingSubPage && !root.searching
            }
        }
    }

    LayoutRow {
        id: layoutRow
        x: 18
        width: parent.width - 36
        visible: !root.searching
    }

    Item {
        width: parent.width
        implicitHeight: 40 + 20

        Rectangle {
            x: 18
            width: parent.width - 36
            height: 40
            radius: 20
            color: root.isDark ? "#3d787880" : "#1f787880"

            Image {
                x: 14
                anchors.verticalCenter: parent.verticalCenter
                width: 15
                height: 15
                source: "qrc:/shared/icons/sf-search.svg"
                sourceSize: Qt.size(45, 45)
                fillMode: Image.PreserveAspectFit
                opacity: 0.55
                layer.enabled: !root.isDark
                layer.effect: MultiEffect { colorization: 1; colorizationColor: root.inkColor }
            }

            TextInput {
                id: searchInput
                anchors.fill: parent
                anchors.leftMargin: 38
                anchors.rightMargin: 40
                verticalAlignment: TextInput.AlignVCenter
                clip: true
                color: root.inkColor
                selectionColor: root.accentColor
                font.family: root.theme.fontFamily
                font.pixelSize: 16
                onAccepted: if (root.searchResults.length > 0) root.openResult(root.searchResults[0])

                FadedText {
                    anchors.fill: parent
                    verticalAlignment: Text.AlignVCenter
                    visible: searchInput.text.length === 0
                    text: "Search"
                    color: root.inkColor
                    opacity: 0.5
                    font: searchInput.font
                }
            }

            Rectangle {
                visible: searchInput.text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 11
                width: 18
                height: 18
                radius: 9
                color: Qt.alpha(root.inkColor, clearMouse.pressed ? 0.6 : 0.4)
                Image {
                    anchors.centerIn: parent
                    width: 8
                    height: 8
                    source: "qrc:/shared/icons/sf-xmark.svg"
                    sourceSize: Qt.size(24, 24)
                    layer.enabled: true
                    layer.effect: MultiEffect { colorization: 1; brightness: root.isDark ? -1 : 0; colorizationColor: root.isDark ? "#000000" : "#ffffff" }
                }
                MouseArea {
                    id: clearMouse
                    anchors.fill: parent
                    anchors.margins: -8
                    cursorShape: Qt.PointingHandCursor
                    onClicked: searchInput.text = ""
                }
            }
        }
    }

    Column {
        id: resultsPage
        width: parent.width
        visible: root.searching
        bottomPadding: 24

        FadedText {
            visible: root.searchResults.length === 0
            width: parent.width
            topPadding: 28
            horizontalAlignment: Text.AlignHCenter
            text: "No settings found"
            color: root.inkColor
            opacity: 0.55
            font.family: root.theme.fontFamily
            font.pixelSize: 16
        }

        Group {
            visible: root.searchResults.length > 0

            Repeater {
                model: root.searchResults

                SettingsRow {
                    id: resultRow
                    required property var modelData
                    label: modelData.label
                    height: 60
                    symbol: modelData.row.symbol || root.pageInfo[modelData.page].symbol
                    tint: modelData.row.symbol ? modelData.row.tint : root.pageInfo[modelData.page].tint
                    pressed: resultMouse.pressed

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        x: resultRow.leadIn
                        width: parent.width - x - 44
                        spacing: 1
                        RowLabel { width: parent.width; text: resultRow.label }
                        RowValue {
                            width: parent.width
                            font.pixelSize: 13
                            text: root.pageInfo[resultRow.modelData.page].title
                        }
                    }

                    Chevron {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 20
                    }

                    MouseArea {
                        id: resultMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.openResult(resultRow.modelData)
                    }
                }
            }
        }
    }

    Column {
        width: parent.width
        visible: !root.searching
        spacing: 20
        bottomPadding: 24

        Flow {
            id: tiles
            readonly property var rowItems: [singRow, vocalsOnlyRow, mixRow, miniRow, pinRow]
            readonly property int count: rowItems.filter(tile => !tile.unsupported).length
            // Two in a row; the last one is wide when it is alone.
            function cell(tile) {
                const shown = rowItems.filter(other => !other.unsupported)
                return count % 2 === 1 && shown[count - 1] === tile ? width : (width - spacing) / 2
            }
            x: 18
            width: parent.width - 36
            spacing: 10

            Tile {
                id: singRow
                label: "Sing mode"
                keywords: "karaoke vocals voice mute"
                symbol: "sf-music-mic"
                tint: "#ff375f"
                unsupported: !singMode.available
                checked: appSettings.singButton
                onToggled: function (next) { appSettings.singButton = next }
            }

            // Off, the Sing button takes the singer out; on, everything else.
            Tile {
                id: vocalsOnlyRow
                label: "Vocals only"
                keywords: "sing acapella a cappella isolate singer remove music instrumental"
                symbol: "sf-music-note"
                tint: "#bf5af2"
                unsupported: !singMode.available || !appSettings.singButton
                checked: appSettings.singVocalsOnly
                onToggled: function (next) { appSettings.singVocalsOnly = next }
            }

            Tile {
                id: mixRow
                label: "AutoMix (Experimental)"
                name: "AutoMix"
                detail: "Experimental"
                keywords: "beta crossfade transition dj blend mix songs gapless"
                symbol: "sf-sparkle"
                tint: "#ff9f0a"
                unsupported: !singMode.mixAvailable
                checked: appSettings.autoMix
                onToggled: function (next) {
                    appSettings.autoMix = next
                    if (!next)
                        return
                    // Two blends on top of each other would spoil both.
                    const player = String(playerBackend.source).toLowerCase()
                    const spotify = player.indexOf("spotify") >= 0
                    const apple = player === "com.apple.music"
                    root.alertView.open({
                        title: "AutoMix Is Experimental",
                        message: "Some songs may not blend well yet.\n\n" + (spotify
                            ? "In Spotify, open Settings → Playback and turn off Crossfade and Automix. Otherwise songs get mixed twice."
                            : apple
                            ? "In Music, open Settings → Playback and turn off Crossfade or AutoMix. Otherwise songs get mixed twice."
                            : "If your music app has Crossfade or its own AutoMix, turn it off in its playback settings. Otherwise songs get mixed twice."),
                        actions: ["OK"]
                    })
                }
            }

            Tile {
                id: miniRow
                unsupported: Qt.platform.os === "android"
                label: "Mini player"
                symbol: "sym-mini"
                tint: "#ff9f0a"
                checked: root.appWindow.miniPlayer
                onToggled: function (next) { root.appWindow.setMiniPlayer(next) }
            }

            Tile {
                id: pinRow
                label: "Keep window on top"
                name: "Stay on top"
                keywords: "pin always"
                symbol: "sym-pin"
                tint: "#30b35a"
                checked: root.appWindow.pinned
                onToggled: function (next) { root.appWindow.setPinned(next) }
            }
        }

        // Windows and Linux download the voice model separately.
        Group {
            id: modelGroup
            visible: !singModelRow.unsupported

            ActionRow {
                id: singModelRow
                unsupported: !singMode.available || !singModel.required
                label: singModel.downloading ? "Stop downloading voice model"
                    : singModel.ready ? "Remove voice model" : "Download voice model"
                keywords: "sing"
                symbol: "sym-download"
                tint: "#ff375f"
                height: 54
                tvValue: singModel.downloading ? Math.round(singModel.progress * 100) + "%" : singModel.sizeText
                valueText: tvValue
                destructive: singModel.ready
                onTriggered: {
                    if (singModel.downloading) {
                        singModel.cancel()
                    } else if (singModel.ready) {
                        singMode.enabled = false
                        singModel.remove()
                    } else {
                        singModel.download()
                    }
                }
            }
        }

        Group {
            id: themeGroup

            ChoiceRow {
                id: themeRow
                label: "Theme"
                keywords: "dark light mode appearance"
                valueText: root.sheetTheme === "light" ? "Light" : "Dark"
                options: [
                    { label: "Light", value: "light" },
                    { label: "Dark", value: "dark" }
                ]
                onPicked: function (v) { root.appWindow.uiTheme = v }
            }
        }

        Group {
            id: pagesGroup

            PageRow { page: "lyrics"; valueText: root.styleLabel() }
            PageRow { page: "text"; valueText: root.fontLabel(appSettings.fontFamily) }
            PageRow {
                page: "floating"
                unsupported: !root.canFloat
                keywords: "overlay on top desktop other apps game"
                valueText: appSettings.floatingLyrics ? "On" : "Off"
            }
            PageRow { page: "artwork" }
            PageRow {
                id: glassRow
                page: "liquidGlass"
                valueText: root.glassAppearanceLabel()
                // The TV layout offers these instead of the page.
                readonly property var options: root.glassPresetOptions
                function picked(v) {
                    root.appWindow.liquidGlass = v >= 0
                    if (v >= 0)
                        appSettings.glassAppearance = v
                }
            }
            PageRow { page: "looks"; valueText: root.lookLabel() }
            PageRow {
                page: "buttons"
                // macOS (Old) has none of them.
                unsupported: root.appWindow.effectiveUiStyle === "macos_old"
                valueText: root.buttonsHidden > 0 ? root.buttonsHidden + " hidden" : ""
            }
            PageRow { page: "sources"; valueText: root.sourcesOn + " on" }
        }

        Group {
            id: aroundGroup

            PageRow {
                id: recapRow
                page: "recap"
                label: "Your week"
                keywords: "recap most played songs listening history stats"
            }
            PageRow {
                id: favoritesRow
                page: "favorites"
                keywords: "favorite favourite star liked loved songs saved lyrics lines quotes"
            }
            PageRow { page: "devices"; valueText: deviceSync.code.length === 0 ? "Off" : deviceSync.others.length > 0 ? deviceSync.others.length + " connected" : "On" }
            PageRow { page: "lights"; valueText: lightShow.deskOn || lightShow.roomOn ? "On" : "Off" }
        }

        Group {
            id: appGroup

            PageRow { page: "advanced" }
            PageRow { page: "about"; badge: updateChecker.updateAvailable; valueText: updateChecker.currentVersion }
            ActionRow {
                id: discordRow
                label: "Join our Discord"
                // Spelled out for TVs, which often have no browser to open it in.
                tvValue: "necois.gay/discord"
                keywords: "server community chat help support"
                symbol: "sym-people"
                tint: "#5865f2"
                height: 54
                onTriggered: Qt.openUrlExternally("https://necois.gay/discord")
            }
            PageRow { id: developerRow; page: "developer"; visible: appSettings.developerMode; unsupported: !appSettings.developerMode }
        }
    }

    // --- Pages ---

    subPageData: Item {
        width: parent ? parent.width : 0
        implicitHeight: {
            for (let i = 0; i < children.length; ++i) {
                if (children[i].page === root.activeSubPage)
                    return children[i].implicitHeight
            }
            return 0
        }

        Page {
            page: "looks"

            Group {
                id: looksGroup
                note: "A look keeps the layout, lyrics style, text, buttons, glass and artwork together. You can also switch looks from the player's menu, or copy one as a code and send it to a friend."
                Repeater {
                    model: appSettings.looks
                    MenuRow {
                        required property var modelData
                        readonly property bool inUse: appSettings.currentLook === modelData.id
                        label: modelData.name
                        keywords: "preset"
                        valueText: inUse ? "In use" : root.uiStyleLabel(modelData.uiStyle)
                        options: {
                            const list = inUse ? [] : [{ label: "Use this look", value: "use" }, { label: "Update to current", value: "update" }]
                            if (!root.fullScreen)
                                list.push({ label: "Copy code to share", value: "share" }, { label: "Rename", value: "rename" })
                            list.push({ label: "Delete", value: "delete" })
                            return list
                        }
                        // Left and right on a remote would pick from the list, which can delete.
                        function stepOption(by) {}
                        onPicked: function (v) { root.lookPicked(v, modelData) }
                    }
                }
                TextRow {
                    id: renameRow
                    property string look: ""
                    label: "Name"
                    unsupported: look.length === 0
                    onCommitted: function (text) { appSettings.renameLook(look, text) }
                    onEditingEnded: look = ""
                }
                ActionRow {
                    label: "Save this look"
                    keywords: "preset theme"
                    unsupported: appSettings.currentLook.length > 0
                    onTriggered: root.saveLook()
                }
                ActionRow {
                    label: "Paste a look"
                    keywords: "share shared import code friend"
                    unsupported: root.fullScreen || root.appWindow.isAndroidTv
                    onTriggered: root.addSharedLook()
                }
            }
        }

        Page {
            page: "buttons"

            Group {
                id: buttonsGroup
                readonly property string layout: root.appWindow.effectiveUiStyle
                readonly property bool phone: layout === "ios" || layout === "phone_landscape"
                readonly property bool bare: layout === "tvos" || layout === "macos_old"
                note: "Hide what you don't use for a cleaner player. Without its button, Favorite moves to the player's menu. The mini player keeps its own."
                SwitchRow {
                    label: "Favorite button"
                    keywords: "star hide"
                    unsupported: buttonsGroup.bare
                    checked: appSettings.starShown
                    onToggled: function (next) { appSettings.showButton("star", next) }
                }
                SwitchRow {
                    label: "Volume"
                    keywords: "slider bar hide"
                    unsupported: buttonsGroup.bare
                    checked: appSettings.volumeShown
                    onToggled: function (next) { appSettings.showButton("volume", next) }
                }
                SwitchRow {
                    label: "AirPlay"
                    keywords: "music app source hide"
                    unsupported: buttonsGroup.bare
                    checked: appSettings.airplayShown
                    onToggled: function (next) { appSettings.showButton("airplay", next) }
                }
                SwitchRow {
                    label: "Queue"
                    keywords: "playing next hide"
                    unsupported: !buttonsGroup.phone
                    checked: appSettings.queueShown
                    onToggled: function (next) { appSettings.showButton("queue", next) }
                }
                SwitchRow {
                    label: "Sing button"
                    keywords: "karaoke vocals hide"
                    unsupported: !singMode.available || buttonsGroup.layout === "macos_old"
                    checked: appSettings.singButton
                    onToggled: function (next) { appSettings.singButton = next }
                }
            }
        }

        Page {
            page: "liquidGlass"
            spacing: 16

            // Scrollable Apple Park photo feed with floating interactive Liquid Glass controls
            Item {
                id: glassPreviewWrapper
                width: parent.width
                height: 376

                SmoothRect {
                    id: glassPreviewMask
                    anchors.fill: glassPreviewCard
                    radius: 34
                    color: "white"
                    antialiasing: true
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                }

                Item {
                    id: glassPreviewCard
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    height: 376
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: glassPreviewMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    // Backdrop container sampled by the floating Liquid Glass controls
                    Item {
                        id: previewBackdrop
                        anchors.fill: parent

                        Rectangle {
                            anchors.fill: parent
                            color: root.groupBgColor
                        }

                        Flickable {
                            id: previewFeed
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.DragAndOvershootBounds
                            flickableDirection: Flickable.VerticalFlick
                            contentWidth: width
                            contentHeight: previewFeedCol.implicitHeight
                            readonly property real initialScrollY: 0
                            contentY: initialScrollY

                            Column {
                                id: previewFeedCol
                                width: previewFeed.width
                                bottomPadding: 92
                                spacing: 20

                                // Full-bleed Apple Park hero photo + Welcome header
                                Column {
                                    width: previewFeedCol.width
                                    spacing: 16

                                    Image {
                                        width: parent.width
                                        height: 318
                                        source: "qrc:/shared/preview/apple-park.jpg"
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        mipmap: true
                                    }

                                    Column {
                                        width: parent.width - 32
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 2

                                        Text {
                                            width: parent.width
                                            text: "Welcome to Apple Park"
                                            color: root.inkColor
                                            font.family: root.theme.fontFamily
                                            font.pixelSize: 25
                                            font.weight: Font.Bold
                                            font.letterSpacing: -0.5
                                        }

                                        FadedText {
                                            width: parent.width
                                            text: "Cupertino, California"
                                            color: root.inkColor
                                            opacity: 0.52
                                            font.family: root.theme.fontFamily
                                            font.pixelSize: 22
                                            font.weight: Font.DemiBold
                                            font.letterSpacing: -0.4
                                            bottomPadding: 10
                                        }

                                        Text {
                                            width: parent.width
                                            text: "Learn about the design and history of Apple Park, and discover its unique nature and beauty."
                                            color: root.inkColor
                                            opacity: 0.90
                                            font.family: root.theme.fontFamily
                                            font.pixelSize: 15
                                            font.weight: Font.Medium
                                            lineHeight: 1.24
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }

                                // Inset Apple Park story cards matching the feed order
                                Repeater {
                                    model: [
                                        {
                                            image: "qrc:/shared/preview/architecture.jpg",
                                            title: "The Architecture",
                                            body: "Apple Park was made for walking and exploring. The innovative design elements emphasize openness and connection to nature."
                                        },
                                        {
                                            image: "qrc:/shared/preview/pond.jpg",
                                            title: "The Pond",
                                            body: "With gently lapping waves and a surrounding of trees, it’s one of the most serene spots on campus."
                                        },
                                        {
                                            image: "qrc:/shared/preview/rainbow.jpg",
                                            title: "The Rainbow",
                                            body: "One of the most iconic features of Apple Park, the Rainbow brings much joy to all who experience it."
                                        }
                                    ]

                                    Column {
                                        id: previewStory
                                        required property var modelData
                                        required property int index
                                        width: previewFeedCol.width
                                        spacing: 14

                                        Item {
                                            width: parent.width - 32
                                            height: 214
                                            anchors.horizontalCenter: parent.horizontalCenter

                                            SmoothRect {
                                                id: storyPhotoMask
                                                anchors.fill: parent
                                                radius: 22
                                                color: "white"
                                                antialiasing: true
                                                visible: false
                                                layer.enabled: true
                                                layer.smooth: true
                                            }

                                            Image {
                                                anchors.fill: parent
                                                source: previewStory.modelData.image
                                                fillMode: Image.PreserveAspectCrop
                                                smooth: true
                                                mipmap: true
                                                asynchronous: true
                                                layer.enabled: true
                                                layer.smooth: true
                                                layer.effect: MultiEffect {
                                                    maskEnabled: true
                                                    maskSource: storyPhotoMask
                                                    maskThresholdMin: 0.5
                                                    maskSpreadAtMin: 1.0
                                                }
                                            }
                                        }

                                        Column {
                                            width: parent.width - 32
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            spacing: 5

                                            Text {
                                                width: parent.width
                                                text: previewStory.modelData.title
                                                color: root.inkColor
                                                font.family: root.theme.fontFamily
                                                font.pixelSize: 19
                                                font.weight: Font.Bold
                                                font.letterSpacing: -0.3
                                            }

                                            Text {
                                                width: parent.width
                                                text: previewStory.modelData.body
                                                color: root.inkColor
                                                opacity: 0.90
                                                font.family: root.theme.fontFamily
                                                font.pixelSize: 15
                                                font.weight: Font.Medium
                                                lineHeight: 1.24
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Subtle right-edge scroll indicator inside the preview card
                        Rectangle {
                            readonly property real trackTop: 28
                            readonly property real trackH: Math.max(1, parent.height - 56)
                            readonly property real ratio: Math.min(1.0, Math.max(0.08, previewFeed.visibleArea.heightRatio))
                            readonly property real pos: Math.min(1.0 - ratio, Math.max(0.0, previewFeed.visibleArea.yPosition))
                            anchors.right: parent.right
                            anchors.rightMargin: 5
                            y: trackTop + pos * trackH
                            width: 3
                            height: Math.max(24, ratio * trackH)
                            radius: 1.5
                            color: root.inkColor
                            opacity: previewFeed.moving ? 0.45 : (previewFeed.contentY > 2 ? 0.24 : 0.0)
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                        }
                    }

                    // Floating bottom Liquid Glass filter button + Search pill
                    Item {
                        id: previewFloatingBar
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 20
                        height: 48

                        // Circular Liquid Glass filter button (SF Symbol: line.3.horizontal.decrease)
                        Item {
                            id: previewFilterBtn
                            width: 48
                            height: 48
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter

                            transform: [
                                Scale {
                                    origin.x: previewFilterBtn.width * 0.5
                                    origin.y: previewFilterBtn.height * 0.5
                                    xScale: root.appWindow.liquidGlass ? previewFilterGlass.hostScaleX : (previewFilterMouse.pressed ? 0.95 : 1.0)
                                    yScale: root.appWindow.liquidGlass ? previewFilterGlass.hostScaleY : (previewFilterMouse.pressed ? 0.95 : 1.0)
                                },
                                Translate {
                                    x: root.appWindow.liquidGlass ? previewFilterGlass.hostTx : 0
                                    y: root.appWindow.liquidGlass ? previewFilterGlass.hostTy : 0
                                }
                            ]

                            SoftShadow {
                                anchors.fill: parent
                                offsetY: 6
                                radius: 24
                                blur: 20
                                spread: 0
                                color: "#38000000"
                            }

                            LiquidGlassView {
                                id: previewFilterGlass
                                anchors.fill: parent
                                visible: root.appWindow.liquidGlass
                                backdropSource: previewBackdrop
                                material: "regular"
                                dark: root.isDark
                                glassAppearance: appSettings.glassAppearance
                                cornerRadius: 24
                                capturePad: 20
                                pressScaleAmount: 0.10
                                pressTranslateAmount: 9.0
                                pressGrowPx: 6.0
                                liveCapture: root.activeSubPage === "liquidGlass"
                                    && (root.showingSubPage || root.pageProgress > 0.01)
                            }

                            SmoothRect {
                                anchors.fill: parent
                                visible: !root.appWindow.liquidGlass
                                radius: 24
                                color: root.isDark ? "#cc242428" : "#d9f6f6fa"
                                border.width: 1
                                border.color: root.isDark ? "#29ffffff" : "#24000000"
                                antialiasing: true
                            }

                            Image {
                                anchors.centerIn: parent
                                width: 20
                                height: 13
                                source: "qrc:/shared/icons/sf-filter.svg"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: false
                                sourceSize.width: 60
                                sourceSize.height: 40
                                layer.enabled: !root.isDark
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: root.inkColor
                                }
                            }

                            MouseArea {
                                id: previewFilterMouse
                                anchors.fill: parent
                                preventStealing: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: function (ev) {
                                    if (!root.appWindow.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewFilterGlass.beginPress(g.x, g.y, ev.x, ev.y)
                                }
                                onPositionChanged: function (ev) {
                                    if (!pressed || !root.appWindow.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewFilterGlass.updatePress(g.x, g.y, ev.x, ev.y)
                                }
                                onReleased: if (root.appWindow.liquidGlass) previewFilterGlass.endPress()
                                onCanceled: if (root.appWindow.liquidGlass) previewFilterGlass.endPress()
                            }
                        }

                        // Pill Liquid Glass Search bar (SF Symbol: magnifyingglass)
                        Item {
                            id: previewSearchBtn
                            anchors.left: previewFilterBtn.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 48

                            transform: [
                                Scale {
                                    origin.x: previewSearchBtn.width * 0.5
                                    origin.y: previewSearchBtn.height * 0.5
                                    xScale: root.appWindow.liquidGlass ? previewSearchGlass.hostScaleX : (previewSearchMouse.pressed ? 0.97 : 1.0)
                                    yScale: root.appWindow.liquidGlass ? previewSearchGlass.hostScaleY : (previewSearchMouse.pressed ? 0.97 : 1.0)
                                },
                                Translate {
                                    x: root.appWindow.liquidGlass ? previewSearchGlass.hostTx : 0
                                    y: root.appWindow.liquidGlass ? previewSearchGlass.hostTy : 0
                                }
                            ]

                            SoftShadow {
                                anchors.fill: parent
                                offsetY: 6
                                radius: 24
                                blur: 20
                                spread: 0
                                color: "#38000000"
                            }

                            LiquidGlassView {
                                id: previewSearchGlass
                                anchors.fill: parent
                                visible: root.appWindow.liquidGlass
                                backdropSource: previewBackdrop
                                material: "regular"
                                dark: root.isDark
                                glassAppearance: appSettings.glassAppearance
                                cornerRadius: 24
                                capturePad: 20
                                pressScaleAmount: 0.06
                                pressTranslateAmount: 8.0
                                pressGrowPx: 8.0
                                liveCapture: root.activeSubPage === "liquidGlass"
                                    && (root.showingSubPage || root.pageProgress > 0.01)
                            }

                            SmoothRect {
                                anchors.fill: parent
                                visible: !root.appWindow.liquidGlass
                                radius: 24
                                color: root.isDark ? "#cc242428" : "#d9f6f6fa"
                                border.width: 1
                                border.color: root.isDark ? "#29ffffff" : "#24000000"
                                antialiasing: true
                            }

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 15
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Image {
                                    width: 17
                                    height: 17
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: "qrc:/shared/icons/sf-search.svg"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: false
                                    sourceSize.width: 52
                                    sourceSize.height: 52
                                    layer.enabled: !root.isDark
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.inkColor
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Search"
                                    color: root.inkColor
                                    opacity: 0.88
                                    font.family: root.theme.fontFamily
                                    font.pixelSize: 17
                                    font.weight: Font.Normal
                                    font.letterSpacing: -0.2
                                }
                            }

                            MouseArea {
                                id: previewSearchMouse
                                anchors.fill: parent
                                preventStealing: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: function (ev) {
                                    if (!root.appWindow.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewSearchGlass.beginPress(g.x, g.y, ev.x, ev.y)
                                }
                                onPositionChanged: function (ev) {
                                    if (!pressed || !root.appWindow.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewSearchGlass.updatePress(g.x, g.y, ev.x, ev.y)
                                }
                                onReleased: if (root.appWindow.liquidGlass) previewSearchGlass.endPress()
                                onCanceled: if (root.appWindow.liquidGlass) previewSearchGlass.endPress()
                            }
                        }
                    }
                }
            }

            // Clear <-> Tinted slider capsule card + caption
            Column {
                width: parent.width
                spacing: 10

                Item {
                    width: parent.width
                    height: 60
                    enabled: root.appWindow.liquidGlass
                    opacity: root.appWindow.liquidGlass ? 1.0 : 0.42
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    SmoothRect {
                        id: glassSliderCapsule
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 18
                        anchors.rightMargin: 18
                        height: 60
                        radius: 30
                        color: root.groupBgColor
                        antialiasing: true

                        property real lastGlassValue: appSettings.glassAppearance

                        function triggerClearBounce() {
                            clearBackBounce.restart()
                            clearFrontBounce.restart()
                        }

                        function triggerTintedBounce() {
                            tintedBackBounce.restart()
                            tintedFrontBounce.restart()
                        }

                        function commitGlassValue(frac, forceBounce) {
                            const snapped = Math.round(Math.max(0.0, Math.min(1.0, frac)) * 20.0) / 20.0
                            if (snapped <= 0.0005 && (lastGlassValue > 0.0005 || forceBounce))
                                triggerClearBounce()
                            else if (snapped >= 0.9995 && (lastGlassValue < 0.9995 || forceBounce))
                                triggerTintedBounce()
                            lastGlassValue = snapped
                            appSettings.glassAppearance = snapped
                        }

                        // Clear icon (SF Symbol: capsule.on.rectangle — 2-layer staggered bounce)
                        Item {
                            id: clearIconBtn
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24

                            Item {
                                anchors.centerIn: parent
                                width: 21
                                height: 17
                                opacity: appSettings.glassAppearance <= 0.02 ? 0.88 : 0.52
                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                Image {
                                    id: clearBackLayer
                                    anchors.fill: parent
                                    source: "qrc:/shared/icons/sf-glass-clear-back.svg"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: false
                                    sourceSize.width: 64
                                    sourceSize.height: 52
                                    transformOrigin: Item.Center
                                    layer.enabled: !root.isDark
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.inkColor
                                    }

                                    SequentialAnimation {
                                        id: clearBackBounce
                                        NumberAnimation { target: clearBackLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: clearBackLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: clearBackLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                    }
                                }

                                Image {
                                    id: clearFrontLayer
                                    anchors.fill: parent
                                    source: "qrc:/shared/icons/sf-glass-clear-front.svg"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: false
                                    sourceSize.width: 64
                                    sourceSize.height: 52
                                    transformOrigin: Item.Center
                                    layer.enabled: !root.isDark
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.inkColor
                                    }

                                    SequentialAnimation {
                                        id: clearFrontBounce
                                        PauseAnimation { duration: 75 }
                                        NumberAnimation { target: clearFrontLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: clearFrontLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: clearFrontLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: glassSliderCapsule.commitGlassValue(0.0, true)
                            }
                        }

                        // Subtle detent dots at 0%, 50%, 100% under the slider track
                        Item {
                            anchors.left: glassAppearanceSlider.left
                            anchors.right: glassAppearanceSlider.right
                            anchors.leftMargin: glassAppearanceSlider.contractedWidth * 0.5
                            anchors.rightMargin: glassAppearanceSlider.contractedWidth * 0.5
                            y: glassAppearanceSlider.y + glassAppearanceSlider.height + 2
                            height: 4

                            Repeater {
                                model: 3
                                Rectangle {
                                    required property int index
                                    x: (parent.width * (index / 2.0)) - width * 0.5
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 3
                                    height: 3
                                    radius: 1.5
                                    color: root.inkColor
                                    opacity: 0.28
                                }
                            }
                        }

                        LiquidGlassSlider {
                            id: glassAppearanceSlider
                            anchors.left: clearIconBtn.right
                            anchors.leftMargin: 10
                            anchors.right: tintedIconBtn.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            height: 28
                            trackHeight: 6
                            contractedWidth: 38
                            contractedHeight: 24
                            expandedWidth: 56
                            expandedHeight: 36
                            wheelEnabled: false
                            value: appSettings.glassAppearance
                            liquidGlass: root.liquidGlass
                            dark: root.isDark
                            cardBgColor: root.groupBgColor
                            minimumTrackColor: root.sliderTrackColor
                            maximumTrackColor: root.sliderTrackColor
                            onMoved: function (frac) {
                                glassSliderCapsule.commitGlassValue(frac, false)
                            }
                        }

                        // Tinted icon (SF Symbol: capsule.on.rectangle.fill — 2-layer staggered bounce)
                        Item {
                            id: tintedIconBtn
                            anchors.right: parent.right
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: 24

                            Item {
                                anchors.centerIn: parent
                                width: 22
                                height: 18
                                opacity: appSettings.glassAppearance >= 0.98 ? 0.90 : 0.58
                                Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                                Image {
                                    id: tintedBackLayer
                                    anchors.fill: parent
                                    source: "qrc:/shared/icons/sf-glass-tinted-back.svg"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: false
                                    sourceSize.width: 66
                                    sourceSize.height: 54
                                    transformOrigin: Item.Center
                                    layer.enabled: !root.isDark
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.inkColor
                                    }

                                    SequentialAnimation {
                                        id: tintedBackBounce
                                        NumberAnimation { target: tintedBackLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: tintedBackLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: tintedBackLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                    }
                                }

                                Image {
                                    id: tintedFrontLayer
                                    anchors.fill: parent
                                    source: "qrc:/shared/icons/sf-glass-tinted-front.svg"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: false
                                    sourceSize.width: 66
                                    sourceSize.height: 54
                                    transformOrigin: Item.Center
                                    layer.enabled: !root.isDark
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.inkColor
                                    }

                                    SequentialAnimation {
                                        id: tintedFrontBounce
                                        PauseAnimation { duration: 75 }
                                        NumberAnimation { target: tintedFrontLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: tintedFrontLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: tintedFrontLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                    }
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: Qt.PointingHandCursor
                                onClicked: glassSliderCapsule.commitGlassValue(1.0, true)
                            }
                        }
                    }
                }

                FadedText {
                    width: parent.width
                    leftPadding: 34
                    rightPadding: 34
                    text: "Clear is more transparent and tinted increases opacity, adding contrast to content and controls."
                    color: root.inkColor
                    opacity: 0.62
                    font.family: root.theme.fontFamily
                    font.pixelSize: 13
                    lineHeight: 1.24
                    wrapMode: Text.WordWrap
                }
            }

            Group {
                id: glassToggleGroup
                SwitchRow {
                    label: "Liquid Glass"
                    checked: root.appWindow.liquidGlass
                    onToggled: function (next) { root.appWindow.liquidGlass = next }
                    // Left and right on a remote control move the slider above.
                    function adjust(direction) {
                        appSettings.glassAppearance = root.clamp(appSettings.glassAppearance + direction * 0.05, 0, 1)
                    }
                }
            }
        }

        // The computer's own fonts, each written in itself.
        Page {
            id: fontPage
            page: "font"
            spacing: 12
            bottomPadding: 0
            visible: root.fontSlide > 0
            opacity: root.fontSlide
            transform: Translate { x: fontPage.width * (1 - root.fontSlide) }

            SmoothRect {
                x: 18
                width: parent.width - 36
                height: 44
                radius: 22
                color: root.groupBgColor
                antialiasing: true

                TextInput {
                    id: fontSearch
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    color: root.inkColor
                    selectionColor: root.accentColor
                    font.family: root.theme.fontFamily
                    font.pixelSize: 16
                    onAccepted: focus = false

                    FadedText {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: fontSearch.text.length === 0
                        text: "Search fonts"
                        color: root.inkColor
                        opacity: 0.5
                        font: fontSearch.font
                    }
                }
            }

            SmoothRect {
                x: 18
                width: parent.width - 36
                height: Math.max(208, root.viewportHeight - 148)
                radius: 26
                color: root.groupBgColor
                antialiasing: true

                FadedText {
                    anchors.centerIn: parent
                    visible: fontList.count === 0
                    text: "No fonts found"
                    color: root.inkColor
                    opacity: 0.55
                    font.family: root.theme.fontFamily
                    font.pixelSize: 16
                }

                ListView {
                    id: fontList
                    objectName: "fontList"
                    anchors.fill: parent
                    anchors.topMargin: 6
                    anchors.bottomMargin: 6
                    clip: true
                    boundsBehavior: Flickable.DragAndOvershootBounds
                    model: {
                        if (!root.fontsWanted) return []
                        const wanted = fontSearch.text.trim().toLowerCase()
                        const all = appSettings.installedFonts()
                        return wanted.length === 0 ? all : all.filter(name => name.toLowerCase().includes(wanted))
                    }
                    delegate: Item {
                        id: fontRow
                        required property string modelData
                        readonly property bool chosen: root.ownFont === modelData
                        width: fontList.width
                        height: 48
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: modelData
                        Accessible.checked: chosen

                        Rectangle {
                            anchors.fill: parent
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            radius: 14
                            color: fontMouse.pressed ? (root.isDark ? "#1fffffff" : "#14000000") : "transparent"
                        }
                        Text {
                            anchors.fill: parent
                            anchors.leftMargin: 20
                            anchors.rightMargin: 48
                            verticalAlignment: Text.AlignVCenter
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            text: fontRow.modelData
                            color: root.inkColor
                            font.family: fontRow.modelData
                            font.pixelSize: 17
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 20
                            anchors.verticalCenter: parent.verticalCenter
                            visible: fontRow.chosen
                            text: "✓"
                            color: root.accentColor
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            id: fontMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: appSettings.fontFamily = "family:" + fontRow.modelData
                        }
                    }
                }
            }
        }

        Page {
            id: textPage
            page: "text"
            // Steps aside for the fonts, which open from here.
            visible: (root.activeSubPage === "text" || root.activeSubPage === "font") && root.fontSlide < 1
            opacity: 1 - root.fontSlide
            transform: Translate { x: -textPage.width * 0.3 * root.fontSlide }

            Item {
                width: parent.width
                implicitHeight: 210
                LyricsPreview {
                    x: 18
                    width: parent.width - 36
                    height: 210
                    theme: root.theme
                    backdropSource: root.backdropSource
                    running: root.showingSubPage && root.activeSubPage === "text"
                }
            }

            Group {
                id: typeGroup
                MenuRow {
                    label: "Font"
                    keywords: "typeface own custom installed"
                    valueText: root.fontLabel(appSettings.fontFamily)
                    options: {
                        const list = [
                            { label: "SF Pro", value: "sf-pro" },
                            { label: "System", value: "system" },
                            { label: "Rounded", value: "rounded" },
                            { label: "Serif", value: "serif" },
                            { label: "Mono", value: "mono" }
                        ]
                        if (root.ownFont.length > 0)
                            list.push({ label: root.ownFont, value: appSettings.fontFamily })
                        // Any other on this computer. Too long a list for a remote control.
                        if (!root.fullScreen && !root.appWindow.isAndroidTv)
                            list.push({ label: "Other…", value: "other" })
                        return list
                    }
                    onPicked: function (v) {
                        if (v === "other") root.openFontPage()
                        else appSettings.fontFamily = v
                    }
                }
                ChoiceRow {
                    label: "Font weight"
                    keywords: "bold heavy"
                    valueText: root.weightLabel(appSettings.lyricsWeight)
                    options: [
                        { label: "Regular", value: 400 },
                        { label: "Medium", value: 500 },
                        { label: "Bold", value: 700 },
                        { label: "Heavy", value: 800 }
                    ]
                    onPicked: function (v) { appSettings.lyricsWeight = v }
                }
                ChoiceRow {
                    label: "Lyric case"
                    keywords: "uppercase lowercase capitals"
                    valueText: root.caseLabel(appSettings.lyricsTextCase)
                    options: [
                        { label: "Original", value: "original" },
                        { label: "UPPERCASE", value: "uppercase" },
                        { label: "lowercase", value: "lowercase" }
                    ]
                    onPicked: function (v) { appSettings.lyricsTextCase = v }
                }
            }

            Group {
                id: sizeGroup
                SliderRow {
                    label: "Text size"
                    keywords: "bigger smaller font"
                    value: appSettings.lyricsFontVh
                    minValue: 3.5
                    maxValue: 8.0
                    stepSize: 0.05
                    onEdited: function (v) { appSettings.lyricsFontVh = v }
                }
                SliderRow {
                    label: "Line spacing"
                    value: appSettings.lyricsSpacing
                    minValue: 0.5
                    maxValue: 1.8
                    stepSize: 0.02
                    valueText: Math.round(appSettings.lyricsSpacing * 100) + "%"
                    onEdited: function (v) { appSettings.lyricsSpacing = v }
                }
            }
        }

        Page {
            page: "artwork"

            Group {
                id: backdropGroup
                title: "Backdrop"
                SwitchRow {
                    unsupported: !wallpaperHost.supported || Qt.platform.os === "android" || Qt.platform.os === "ios"
                    label: "Use as desktop wallpaper"
                    checked: appSettings.desktopWallpaper
                    onToggled: function (next) { appSettings.desktopWallpaper = next }
                }
                SwitchRow {
                    label: "Backdrop pulse"
                    keywords: "beat bass loudness background"
                    checked: appSettings.backdropPulse
                    onToggled: function (next) { appSettings.backdropPulse = next }
                }
                SliderRow {
                    label: "Pulse amount"
                    keywords: "beat bass loudness background"
                    value: appSettings.loudnessGain
                    minValue: 0.0
                    maxValue: 1.0
                    stepSize: 0.01
                    onEdited: function (v) { appSettings.loudnessGain = v }
                }
            }

            Group {
                id: ambientGroup
                title: "Ambient mode"
                ChoiceRow {
                    label: "Scene"
                    keywords: "ambient screensaver tv vinyl record night sky stars artwork"
                    valueText: ({ drift: "Artwork", vinyl: "Vinyl", night: "Night sky" })[appSettings.ambientScene]
                    options: [
                        { label: "Artwork", value: "drift" },
                        { label: "Vinyl", value: "vinyl" },
                        { label: "Night sky", value: "night" }
                    ]
                    onPicked: function (value) { appSettings.ambientScene = value }
                }
                MenuRow {
                    label: "Open by itself"
                    keywords: "ambient screensaver idle minutes automatic"
                    valueText: appSettings.ambientMinutes > 0 ? "After " + appSettings.ambientMinutes + " min" : "Never"
                    options: [
                        { label: "Never", value: 0 },
                        { label: "After 2 min", value: 2 },
                        { label: "After 5 min", value: 5 },
                        { label: "After 10 min", value: 10 },
                        { label: "After 20 min", value: 20 }
                    ]
                    onPicked: function (value) { appSettings.ambientMinutes = value }
                }
            }

            Group {
                id: artworkGroup
                title: "Artwork"
                note: "Each layout remembers its own Immersive artwork and Wide photos."
                SwitchRow {
                    label: "Animated covers"
                    keywords: "video motion"
                    checked: appSettings.animatedCovers
                    onToggled: function (next) { appSettings.animatedCovers = next }
                }
                SwitchRow {
                    label: "Immersive artwork"
                    keywords: "bleed big full"
                    checked: appSettings.bleedArtwork
                    onToggled: function (next) { appSettings.bleedArtwork = next }
                }
                SwitchRow {
                    label: "Wide photos"
                    keywords: "banner landscape 16:9 immersive hero"
                    visible: appSettings.bleedArtwork
                    checked: appSettings.wideArtwork
                    onToggled: function (next) { appSettings.wideArtwork = next }
                }
            }
        }

        Page {
            page: "lights"

            Group {
                id: deskLightGroup
                title: "Desk"
                visible: lightShow.deskSupported
                note: lightShow.deskOn && lightShow.deskStatus.length > 0 ? lightShow.deskStatus + "."
                    : "Your keyboard and mouse take the cover's colours. Needs the free OpenRGB app, with its server started."
                SwitchRow {
                    label: "Keyboard and desk lights"
                    keywords: "rgb openrgb mouse led strip colours colors"
                    unsupported: !lightShow.deskSupported
                    checked: lightShow.deskOn
                    onToggled: function (next) { lightShow.deskOn = next }
                }
            }

            Group {
                id: roomLightGroup
                title: "Room"
                note: lightShow.roomOn && lightShow.roomStatus.length > 0 ? lightShow.roomStatus + "."
                    : "Philips Hue lamps that are on fade to the cover's colours, and get their own light back afterwards."
                SwitchRow {
                    label: "Room lights"
                    keywords: "philips hue lamp bulb smart home colours colors"
                    checked: lightShow.roomOn
                    onToggled: function (next) { lightShow.roomOn = next }
                }
                MenuRow {
                    label: "Room"
                    keywords: "philips hue lamp zone"
                    unsupported: !lightShow.roomOn || lightShow.rooms.length === 0
                    valueText: {
                        const found = lightShow.rooms.find(r => r.value === lightShow.room)
                        return found ? found.label : ""
                    }
                    options: lightShow.rooms
                    onPicked: function (value) { lightShow.room = value }
                }
                ActionRow {
                    label: "Forget this bridge"
                    unsupported: !lightShow.roomPaired
                    destructive: true
                    onTriggered: lightShow.forgetBridge()
                }
            }
        }

        Page {
            page: "floating"

            Group {
                id: floatingGroup
                note: "The line being sung, on top of your other apps. Drag it anywhere while yourLyrics is in front. In other apps, clicks go through it."
                SwitchRow {
                    label: "Show floating lyrics"
                    keywords: "overlay on top desktop other apps game"
                    unsupported: !root.canFloat
                    checked: appSettings.floatingLyrics
                    onToggled: function (next) { appSettings.floatingLyrics = next }
                }
                MenuRow {
                    label: "Background"
                    keywords: "floating style color look"
                    unsupported: !root.canFloat
                    options: [
                        { label: "Dark", value: "dark" },
                        { label: "Light", value: "light" },
                        { label: "Cover colors", value: "cover" }
                    ]
                    valueText: options.find(option => option.value === appSettings.floatingStyle).label
                    onPicked: function (v) { appSettings.floatingStyle = v }
                }
                SliderRow {
                    label: "Size"
                    keywords: "floating bigger smaller"
                    unsupported: !root.canFloat
                    value: appSettings.floatingSize
                    minValue: 14
                    maxValue: 48
                    stepSize: 1
                    valueText: Math.round(appSettings.floatingSize / 20 * 100) + "%"
                    onEdited: function (v) { appSettings.floatingSize = v }
                }
            }
        }

        Page {
            page: "recap"
            RecapView { id: recapView; sheet: root; active: root.pageOpen("recap") }
        }

        Page {
            page: "favorites"
            FavoritesView { id: favoritesView; sheet: root; active: root.pageOpen("favorites") }
        }

        Page {
            page: "devices"

            Group {
                id: syncGroup
                title: "Same song everywhere"
                note: deviceSync.code.length > 0
                    ? (deviceSync.status.length > 0 ? deviceSync.status + ". " : "") + (deviceSync.others.length === 0 ? "Scan it with a phone, or type the code on another device. Anyone who has it can see your song and use your player." : "")
                    : "Devices with the same code show the song and lyrics of the one that plays, and can pause or skip it."
                ActionRow {
                    id: createCodeRow
                    label: "Create a code"
                    keywords: "sync devices phone tv pair"
                    unsupported: deviceSync.code.length > 0
                    onTriggered: {
                        deviceSync.createCode()
                        codeCard.present()
                    }
                }
                TextRow {
                    label: "Join with a code"
                    keywords: "sync devices phone tv pair"
                    placeholder: "XXXX-XXXX-XXXX"
                    capitals: true
                    unsupported: deviceSync.code.length > 0
                    onCommitted: function (text) {
                        if (text.length > 0 && !deviceSync.join(text))
                            root.showStatus("That isn't a full code")
                    }
                }
                SyncCodeCard {
                    id: codeCard
                    width: parent.width
                    height: 268
                    visible: deviceSync.code.length > 0
                    theme: root.theme
                    code: deviceSync.code
                    link: deviceSync.link
                    ink: root.inkColor
                }
                ActionRow {
                    id: codeRow
                    label: "Code"
                    keywords: "sync devices"
                    unsupported: deviceSync.code.length === 0
                    valueText: deviceSync.code
                    tvValue: deviceSync.code
                    onTriggered: {
                        deviceSync.copyCode()
                        root.showStatus("Code copied")
                    }
                }
                ActionRow {
                    label: "Open in the browser"
                    keywords: "sync devices test web page"
                    unsupported: deviceSync.code.length === 0
                    onTriggered: Qt.openUrlExternally(deviceSync.link)
                }
                ActionRow {
                    id: leaveRow
                    label: "Stop syncing"
                    unsupported: deviceSync.code.length === 0
                    destructive: true
                    onTriggered: deviceSync.leave()
                }
            }

            Group {
                id: syncServerGroup
                note: "The server passes messages on but can't read them."
                TextRow {
                    label: "This device"
                    keywords: "name"
                    value: deviceSync.deviceName
                    onCommitted: function (text) { deviceSync.deviceName = text }
                }
                TextRow {
                    label: "Server"
                    keywords: "sync address"
                    value: deviceSync.server
                    placeholder: "sync.example.com"
                    onCommitted: function (text) { deviceSync.server = text }
                }
            }
        }

        Page {
            page: "lyrics"

            Item {
                width: parent.width
                implicitHeight: 170
                LyricsPreview {
                    x: 18
                    width: parent.width - 36
                    height: 170
                    theme: root.theme
                    backdropSource: root.backdropSource
                    running: root.showingSubPage && root.activeSubPage === "lyrics"
                }
            }

            Group {
                id: lyricsGroup
                SwitchRow {
                    id: showLyricsRow
                    label: "Show lyrics"
                    checked: root.appWindow.lyricsVisible
                    // This song has none, so there is nothing to show.
                    readonly property bool usable: root.appWindow.lyricsAvailable
                    enabled: usable
                    opacity: usable ? 1 : 0.4
                    tvValue: !usable ? "None for this song" : checked ? "On" : "Off"
                    onToggled: function (next) { if (usable) root.appWindow.lyricsWanted = next }
                }
                MenuRow {
                    id: styleRow
                    label: "Lyrics style"
                    keywords: "ios macos tvos animation"
                    valueText: root.styleLabel()
                    options: [
                        { label: "Automatic", value: "auto" },
                        { label: "macOS 27", value: "macos" },
                        { label: "macOS 15", value: "macos15" },
                        { label: "iOS 27", value: "ios" },
                        { label: "tvOS 27", value: "tvos" }
                    ]
                    onPicked: function (v) { appSettings.lyricsStyle = v }
                }
                SwitchRow {
                    id: lineByLineRow
                    label: "Line by line"
                    keywords: "word karaoke sync sweep whole"
                    checked: appSettings.lineByLine
                    onToggled: function (next) { appSettings.lineByLine = next }
                }
                SwitchRow {
                    id: seekRow
                    label: "Tap lyric to seek"
                    keywords: "click jump"
                    checked: appSettings.tapToSeek
                    onToggled: function (next) { appSettings.tapToSeek = next }
                }
            }

            Group {
                id: pronunciationGroup
                title: "Pronunciation"
                note: "Pronunciation shows how to say lyrics written in another script."
                SwitchRow {
                    label: "Swap pronunciation & lyrics"
                    keywords: "pronunciation romanization"
                    checked: appSettings.swapPronunciation
                    onToggled: function (next) { appSettings.swapPronunciation = next }
                }
                SwitchRow {
                    label: "Tight spacing"
                    keywords: "pronunciation romanization"
                    checked: appSettings.compactPronunciation
                    onToggled: function (next) { appSettings.compactPronunciation = next }
                }
                SwitchRow {
                    label: "Include English words"
                    keywords: "pronunciation romanization"
                    checked: appSettings.pronounceLatinWords
                    onToggled: function (next) { appSettings.pronounceLatinWords = next }
                }
                SwitchRow {
                    label: "Animate pronunciation"
                    keywords: "pronunciation romanization"
                    checked: appSettings.animatePronunciation
                    onToggled: function (next) { appSettings.animatePronunciation = next }
                }
            }

            Group {
                id: explicitGroup
                title: "Explicit songs"
                SwitchRow {
                    label: "Explicit badge"
                    checked: appSettings.explicitBadge
                    onToggled: function (next) { appSettings.explicitBadge = next }
                }
                SwitchRow {
                    label: "Explicit filter"
                    keywords: "censor swear clean"
                    checked: appSettings.explicitFilter
                    onToggled: function (next) { appSettings.explicitFilter = next }
                }
            }
        }

        Page {
            page: "sources"

            Group {
                id: providerGroup
                note: "yourLyrics looks for lyrics in the sources that are on, from top to bottom. Use the arrows to change the order."
                Repeater {
                    id: providerRows
                    model: appSettings.lyricsProviders.length

                    SwitchRow {
                        id: providerRow
                        required property int index
                        readonly property var providers: appSettings.lyricsProviders
                        readonly property var provider: providers[index]
                        readonly property bool canMoveUp: index > 0
                        readonly property bool canMoveDown: index + 1 < providers.length

                        label: provider ? provider.label : ""
                        checked: Boolean(provider && provider.enabled)
                        labelLeftInset: 24
                        labelRightInset: reorderStack.width + 8
                        labelOpacity: checked ? 1 : 0.5
                        onToggled: function (enabled) {
                            if (provider)
                                appSettings.setLyricsProviderEnabled(provider.id, enabled)
                        }

                        function movePriority(direction) {
                            if (!provider || (direction < 0 ? !canMoveUp : !canMoveDown))
                                return null
                            const target = index + direction
                            appSettings.moveLyricsProvider(provider.id, direction)
                            return providerRows.itemAt(target)
                        }

                        // Priority rank, muted like the value text in other rows
                        FadedText {
                            anchors.left: parent.left
                            anchors.leftMargin: 20
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16
                            text: providerRow.index + 1
                            color: root.inkColor
                            opacity: providerRow.checked ? 0.42 : 0.24
                            font.family: root.theme.fontFamily
                            font.pixelSize: 15
                            font.features: { "tnum": 1 }
                        }

                        // Compact up/down stepper beside the switch
                        Column {
                            id: reorderStack
                            anchors.right: providerRow.switchItem.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter

                            Repeater {
                                model: [-1, 1]

                                Item {
                                    id: moveButton
                                    required property int modelData
                                    readonly property bool up: modelData < 0
                                    readonly property bool available: up ? providerRow.canMoveUp : providerRow.canMoveDown
                                    width: 28
                                    height: 20

                                    Accessible.role: Accessible.Button
                                    Accessible.name: "Move " + providerRow.label + (up ? " up" : " down")
                                    Accessible.onPressAction: if (available) providerRow.movePriority(modelData)

                                    Canvas {
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: moveButton.up ? 1 : -1
                                        width: 12
                                        height: 8
                                        opacity: !moveButton.available ? 0.12
                                            : moveMouse.pressed ? 0.9
                                            : moveMouse.containsMouse ? 0.7 : 0.4
                                        property color strokeColor: root.inkColor
                                        onStrokeColorChanged: requestPaint()
                                        onPaint: {
                                            const ctx = getContext("2d")
                                            ctx.clearRect(0, 0, width, height)
                                            ctx.strokeStyle = strokeColor
                                            ctx.lineWidth = 1.7
                                            ctx.lineCap = "round"
                                            ctx.lineJoin = "round"
                                            ctx.beginPath()
                                            if (moveButton.up) {
                                                ctx.moveTo(2, 6)
                                                ctx.lineTo(6, 2)
                                                ctx.lineTo(10, 6)
                                            } else {
                                                ctx.moveTo(2, 2)
                                                ctx.lineTo(6, 6)
                                                ctx.lineTo(10, 2)
                                            }
                                            ctx.stroke()
                                        }
                                    }

                                    MouseArea {
                                        id: moveMouse
                                        anchors.fill: parent
                                        enabled: moveButton.available
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: providerRow.movePriority(moveButton.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Group {
                id: providerResetGroup
                ActionRow {
                    label: "Reset sources"
                    onTriggered: appSettings.resetLyricsProviders()
                }
            }
        }

        Page {
            page: "advanced"

            Item {
                width: parent.width
                implicitHeight: 170
                LyricsPreview {
                    x: 18
                    width: parent.width - 36
                    height: 170
                    theme: root.theme
                    backdropSource: root.backdropSource
                    running: root.showingSubPage && root.activeSubPage === "advanced"
                }
            }

            Group {
                id: effectsGroup
                title: "Lines"
                // The tvOS style decides these two itself, so they show what it does.
                readonly property bool tvStyle: appSettings.lyricsStyle === "tvos"
                note: tvStyle ? "The tvOS 27 style has no line blur and always fades out sung lines."
                    : appSettings.oldMacLyrics ? "The macOS 15 style remembers its own blur, scale, fade and contrast switches." : ""
                SwitchRow {
                    label: "Line blur"
                    checked: !effectsGroup.tvStyle && appSettings.lineBlur
                    enabled: !effectsGroup.tvStyle
                    opacity: enabled ? 1 : 0.4
                    onToggled: function (next) { if (!effectsGroup.tvStyle) appSettings.lineBlur = next }
                }
                SwitchRow {
                    label: "Line scale"
                    checked: appSettings.lineScale
                    onToggled: function (next) { appSettings.lineScale = next }
                }
                SwitchRow {
                    label: "Line fade transition"
                    checked: appSettings.lineFadeTransition
                    onToggled: function (next) { appSettings.lineFadeTransition = next }
                }
                SwitchRow {
                    label: "Enhanced line contrast"
                    checked: appSettings.enhancedLineContrast
                    onToggled: function (next) { appSettings.enhancedLineContrast = next }
                }
                SwitchRow {
                    label: "Fade completed lines"
                    checked: effectsGroup.tvStyle || appSettings.fadeCompletedLines
                    enabled: !effectsGroup.tvStyle
                    opacity: enabled ? 1 : 0.4
                    onToggled: function (next) { if (!effectsGroup.tvStyle) appSettings.fadeCompletedLines = next }
                }
                SwitchRow {
                    // There is no fill when lines light up whole.
                    label: "Accelerate karaoke fill"
                    checked: appSettings.accelerateFill && !appSettings.lineByLine
                    enabled: !appSettings.lineByLine
                    opacity: enabled ? 1 : 0.4
                    onToggled: function (next) { if (!appSettings.lineByLine) appSettings.accelerateFill = next }
                }
            }

            Group {
                id: timingGroup
                title: "Timing"
                SliderRow {
                    label: "Lyrics timing offset"
                    keywords: "delay sync early late"
                    value: appSettings.lyricsOffsetMs
                    minValue: -2000
                    maxValue: 2000
                    stepSize: 50
                    valueText: root.formatOffset(appSettings.lyricsOffsetMs)
                    onEdited: function (v) { appSettings.lyricsOffsetMs = Math.round(v) }
                }
            }

            Group {
                id: windowGroup
                title: "Window"
                MenuRow {
                    id: scaleRow
                    label: "Interface size"
                    keywords: "ui scaling scale zoom"
                    valueText: root.scaleLabel(appSettings.uiScale)
                    options: root.uiScaleOptions
                    onPicked: function (v) { appSettings.uiScale = v }
                }
            }

            Group {
                id: historyGroup
                title: "Listening history"
                note: "The songs you play, for Your week. It stays on this device, for about a year."
                SwitchRow {
                    label: "Keep listening history"
                    keywords: "recap privacy week"
                    checked: playHistory.enabled
                    onToggled: function (next) { playHistory.enabled = next }
                }
                ActionRow {
                    label: "Clear listening history"
                    keywords: "recap privacy delete"
                    destructive: true
                    onTriggered: root.alertView.confirm(
                        "Clear listening history?",
                        "Every song in Your week will be removed. This can't be undone.",
                        {
                            confirmText: "Clear History",
                            cancelText: "Cancel",
                            destructive: true,
                            onConfirm: function () {
                                playHistory.clear()
                                root.showStatus("Listening history cleared")
                            }
                        })
                }
            }

            Group {
                id: cacheGroup
                title: "Cache"
                note: "Downloaded lyrics and animated covers. Files you added yourself are kept."
                ActionRow {
                    label: "Open cache folder"
                    keywords: "storage space disk"
                    onTriggered: appSettings.openCacheFolder()
                }
                ActionRow {
                    label: "Clear cache"
                    keywords: "storage space disk"
                    destructive: true
                    onTriggered: {
                        root.alertView.confirm(
                            "Clear cache?",
                            "Downloaded lyrics and cached animated covers will be removed.",
                            {
                                confirmText: "Clear Cache",
                                cancelText: "Cancel",
                                destructive: true,
                                onConfirm: function () {
                                    const n = appSettings.clearCache()
                                    root.showStatus(n === 1 ? "Cleared 1 cached file"
                                        : (n > 1 ? ("Cleared " + n + " cached files") : "Cache is already empty"))
                                }
                            }
                        )
                    }
                }
            }

            Group {
                id: resetGroup
                ActionRow {
                    label: "Reset settings"
                    keywords: "defaults"
                    destructive: true
                    onTriggered: {
                        root.alertView.confirm(
                            "Reset settings?",
                            "All appearance, typography, artwork, and lyrics settings will return to their defaults.",
                            {
                                confirmText: "Reset Settings",
                                cancelText: "Cancel",
                                destructive: true,
                                onConfirm: function () {
                                    appSettings.resetDefaults()
                                    lightShow.reset()
                                    root.appWindow.lyricsWanted = false
                                    root.showStatus("Settings reset to defaults")
                                }
                            }
                        )
                    }
                }
            }
        }

        Page {
            page: "about"

            Item {
                width: parent.width
                implicitHeight: identity.implicitHeight

                Column {
                    id: identity
                    width: parent.width
                    spacing: 2

                    Image {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 96
                        height: 96
                        source: "qrc:/shared/update-icon.png"
                        sourceSize: Qt.size(288, 288)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                    }
                    Text {
                        width: parent.width
                        topPadding: 6
                        horizontalAlignment: Text.AlignHCenter
                        text: "yourLyrics"
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 24
                        font.weight: Font.Bold
                        font.letterSpacing: -0.5
                    }
                    FadedText {
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        text: "Version " + updateChecker.currentVersion
                        color: root.inkColor
                        opacity: 0.55
                        font.family: root.theme.fontFamily
                        font.pixelSize: 15
                    }
                }

                MouseArea {
                    anchors.fill: identity
                    onClicked: root.tapVersion()
                }
            }

            UpdateCard {
                id: settingsUpdateCard
                visible: updateChecker.updateAvailable
                x: 18
                width: parent.width - 36
                theme: root.theme
                isDark: root.isDark
                inkColor: root.inkColor
                accentColor: root.accentColor
                cardColor: root.groupBgColor
                showLater: false
                onUpdateClicked: updateChecker.startUpdate()
                onLearnMoreClicked: updateChecker.openReleasePage()
            }

            Group {
                id: aboutGroup
                ActionRow {
                    id: checkUpdatesRow
                    label: updateChecker.checking ? "Checking for updates…" : "Check for updates"
                    tvValue: updateChecker.checking
                        ? "Checking…"
                        : (updateChecker.updateAvailable ? ("v" + updateChecker.version) : "")
                    opacity: updateChecker.checking ? 0.55 : 1.0
                    onTriggered: {
                        if (!updateChecker.checking)
                            updateChecker.check(true)
                    }
                }
                ActionRow {
                    id: replayHelloRow
                    label: "Replay Hello"
                    keywords: "welcome setup intro"
                    onTriggered: root.appWindow.replayHello()
                }
                // Attribution required by the NOTICE file.
                ActionRow {
                    label: "yourLyrics by " + creditRow.tvValue
                    keywords: "github credits author"
                    onTriggered: Qt.openUrlExternally(creditRow.url)
                }
            }
        }

        Page {
            page: "developer"

            Group {
                id: developerGroup
                MenuRow {
                    label: "Backdrop mesh"
                    valueText: root.backdropMeshLabel()
                    options: root.backdropMeshOptions
                    onPicked: function (v) { appSettings.backdropMesh = v }
                }
                SwitchRow {
                    label: "Always warp backdrop"
                    checked: appSettings.backdropAlwaysWarp
                    onToggled: function (next) { appSettings.backdropAlwaysWarp = next }
                }
                SwitchRow {
                    label: "Flat backdrop"
                    checked: appSettings.backdropFlat
                    onToggled: function (next) { appSettings.backdropFlat = next }
                }
                SwitchRow {
                    label: "Show performance stats"
                    checked: appSettings.showStats
                    onToggled: function (next) { appSettings.showStats = next }
                }
                ActionRow {
                    label: "Copy debug info"
                    tvValue: debugInfo.graphics
                    onTriggered: {
                        appSettings.copyToClipboard(debugInfo.report())
                        root.showStatus("Copied " + debugInfo.graphics + " debug info")
                    }
                }
                ActionRow {
                    label: "Reset developer options"
                    onTriggered: {
                        appSettings.resetDeveloperOptions()
                        root.showStatus("Developer options reset")
                    }
                }
                ActionRow {
                    label: "Turn off developer options"
                    destructive: true
                    onTriggered: {
                        appSettings.resetDeveloperOptions()
                        appSettings.developerMode = false
                        if (root.showingSubPage)
                            root.popSubPage()
                        root.showStatus("Developer options are off")
                    }
                }
            }
        }
    }

    // --- About, in the TV layout's list ---
    Item {
        id: versionRow
        visible: false
        readonly property string label: "Version"
        readonly property string tvValue: updateChecker.currentVersion
        // Remote control: select the version to count taps.
        readonly property var remoteAction: function () { root.tapVersion() }
    }
    Item {
        id: creditRow
        visible: false
        readonly property string label: "Made by"
        readonly property string tvValue: "nurislamaibekuly"
        readonly property string url: "https://github.com/nurislamaibekuly/yourLyrics"
    }
    readonly property var aboutSectionRows: {
        const list = []
        if (updateChecker.updateAvailable) {
            list.push({
                label: "yourLyrics " + (updateChecker.version || ""),
                tvValue: updateChecker.sizeText.length > 0
                    ? updateChecker.sizeText
                    : ("Version " + (updateChecker.version || "")),
                updateCard: true,
                noteBlocks: settingsUpdateCard.noteBlocks
            })
            list.push({
                label: updateChecker.actionText,
                tvValue: "",
                remoteAction: function () { updateChecker.startUpdate() }
            })
            list.push({
                label: "Learn More",
                tvValue: "",
                remoteAction: function () { updateChecker.openReleasePage() }
            })
        }
        list.push(versionRow)
        list.push(creditRow)
        list.push(discordRow)
        list.push(replayHelloRow)
        list.push(checkUpdatesRow)
        return list
    }

    // Short confirmations, floating at the bottom of the sheet.
    overlayData: Rectangle {
        id: toast
        property string text: ""
        Connections {
            target: root
            function onStatusToastChanged() { if (root.statusToast.length > 0) toast.text = root.statusToast }
        }
        visible: opacity > 0 && !root.fullScreen
        opacity: root.statusToast.length > 0 && root.isOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - 22 + (1 - opacity) * 14
        width: Math.min(toastText.implicitWidth + 36, root.sheetWidth - 36)
        height: 40
        radius: 20
        color: root.isDark ? "#f248484c" : "#f2ffffff"
        border.width: 0.5
        border.color: root.separatorColor

        Text {
            id: toastText
            anchors.centerIn: parent
            width: Math.min(implicitWidth, root.sheetWidth - 72)
            text: toast.text
            color: root.inkColor
            font.family: root.theme.fontFamily
            font.pixelSize: 14
            font.weight: Font.Medium
            elide: Text.ElideRight
        }
    }
}
