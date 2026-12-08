pragma ComponentBehavior: Bound

import QtQuick
import "../solarium"

// Settings sheet using SheetView + Solarium controls.
SheetView {
    id: root

    required property var appWindow
    required property var menuView
    required property var alertView

    signal openUpdateSheetRequested()

    title: "Settings"
    maxWidth: 420
    grabber: true
    property bool tvPresentation: false
    fullScreenContent: tvPresentation ? televisionSettings : null

    readonly property var sections: {
        const list = [
            { title: "Appearance", rows: appearanceCol.children },
            { title: "Typography", rows: typoCol.children },
            { title: "Window", rows: windowCol.children }
        ]
        if (Qt.platform.os !== "android")
            list.push({ title: "Backdrop", rows: backdropCol.children })
        list.push(
            { title: "Artwork", rows: artworkCol.children },
            { title: "Lyrics", rows: lyricsCol.children },
            { title: "Lyrics Providers", rows: providerCol.children },
            { title: "Cache", rows: cacheCol.children },
            { title: "About", rows: aboutSectionRows },
            { title: "Reset", rows: resetCol.children }
        )
        return list
    }
    readonly property var remoteRows: {
        const result = []
        for (const section of sections) {
            for (let i = 0; i < section.rows.length; ++i) {
                const row = section.rows[i]
                if (row.remoteAction)
                    result.push(row)
            }
        }
        return result
    }
    property var remoteRow: null

    onSheetStateChanged: {
        if (sheetState === "open") {
            tvPresentation = appWindow.effectiveUiStyle === "tvos"
            if (!tvPresentation && appWindow.isAndroidTv)
                remoteRow = remoteRows[0]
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

    function navigate(key, activate, repeat) {
        const tvView = fullScreenItem
        if (tvView) {
            tvView.navigate(key, activate, repeat)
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
            } else if (direction && remoteRow.adjust)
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
        if (!tvView || !tvView.back())
            dismiss(0)
    }

    Component {
        id: televisionSettings
        TvSettingsView {
            enabled: !root.alertView.visible
            theme: root.theme
            sections: root.sections
            status: root.statusToast
            onCloseRequested: root.dismiss(0)
        }
    }

    component SettingsRow: Item {
        id: settingsRow
        property string label: ""
        property string tvValue: ""
        property bool destructive: false
        signal remoteAction()

        width: parent.width

        Rectangle {
            anchors.fill: parent
            anchors.leftMargin: 4
            anchors.rightMargin: 4
            z: 2
            visible: root.remoteRow === settingsRow
            color: "transparent"
            border.color: root.accentColor
            border.width: 2
            radius: 12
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

    // Reusable settings sheet UI building blocks
    component SectionHeading: Text {
        width: parent.width
        leftPadding: 36
        rightPadding: 36
        topPadding: 6
        bottomPadding: 8
        color: root.inkColor
        opacity: 0.66
        font.family: root.theme.fontFamily
        font.pixelSize: 13
        font.weight: Font.Medium
    }

    component Divider: Rectangle {
        width: parent.width - 40
        x: 20
        height: 0.5
        color: root.separatorColor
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

        width: parent.width
        height: 52

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 20 + switchRow.labelLeftInset
            anchors.right: sw.left
            anchors.rightMargin: 12 + switchRow.labelRightInset
            text: parent.label
            color: root.inkColor
            opacity: switchRow.labelOpacity
            Behavior on opacity { NumberAnimation { duration: 160 } }
            font.family: root.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.Normal
            elide: Text.ElideRight
        }

        LiquidGlassSwitch {
            id: sw
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
            checked: parent.checked
            liquidGlass: root.liquidGlass
            dark: root.isDark
            cardBgColor: root.groupBgColor
            onToggled: function (next) { parent.toggled(next) }
        }
    }

    component MenuRow: SettingsRow {
        id: mrow
        property string valueText: ""
        property var options: []
        signal picked(var value)
        tvValue: valueText
        onRemoteAction: openMenu()

        width: parent.width
        height: 52

        Item {
            id: menuAnchor
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 16
            width: 1
            height: 1
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.right: valLabel.left
            anchors.rightMargin: 12
            text: mrow.label
            color: root.inkColor
            font.family: root.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.Normal
            elide: Text.ElideRight
        }

        Text {
            id: valLabel
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: menuChevron.left
            anchors.rightMargin: 7
            text: mrow.valueText
            color: root.inkColor
            opacity: 0.55
            font.family: root.theme.fontFamily
            font.pixelSize: 15
            font.weight: Font.Normal
        }

        Canvas {
            id: menuChevron
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
            width: 10
            height: 10
            opacity: 0.34
            property color ink: root.inkColor
            onInkChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = ink
                ctx.lineWidth = 1.6
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.beginPath()
                ctx.moveTo(2, 3.5)
                ctx.lineTo(5, 6.8)
                ctx.lineTo(8, 3.5)
                ctx.stroke()
            }
        }

        function openMenu() {
            if (!root.menuView || options.length === 0)
                return
            const items = options.map(opt => ({
                label: opt.label,
                onSelect: function () { mrow.picked(opt.value) }
            }))
            root.menuView.openAt(menuAnchor, items, "bottom-end", valLabel)
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: mrow.openMenu()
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

        width: parent.width
        height: 84

        Text {
            anchors.top: parent.top
            anchors.topMargin: 14
            anchors.left: parent.left
            anchors.leftMargin: 20
            text: srow.label
            color: root.inkColor
            font.family: root.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.Normal
        }

        Text {
            visible: srow.valueText.length > 0
            anchors.top: parent.top
            anchors.topMargin: 15
            anchors.right: parent.right
            anchors.rightMargin: 20
            text: srow.valueText
            color: root.inkColor
            opacity: 0.55
            font.family: root.theme.fontFamily
            font.pixelSize: 15
            font.weight: Font.Normal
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
                const clamped = Math.max(srow.minValue, Math.min(srow.maxValue, snapped))
                srow.edited(clamped)
            }
        }
    }

    component ActionRow: SettingsRow {
        id: arow
        property bool roundTop: false
        property bool roundBottom: false
        signal triggered()
        onRemoteAction: triggered()

        width: parent.width
        height: 52

        Rectangle {
            anchors.fill: parent
            topLeftRadius: arow.roundTop ? 26 : 0
            topRightRadius: arow.roundTop ? 26 : 0
            bottomLeftRadius: arow.roundBottom ? 26 : 0
            bottomRightRadius: arow.roundBottom ? 26 : 0
            color: arowMouse.pressed
                ? (root.isDark ? "#26ffffff" : "#18000000")
                : "transparent"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 20
            text: arow.label
            color: arow.destructive ? root.dangerColor : root.inkColor
            font.family: root.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.Normal
        }

        Canvas {
            visible: !arow.destructive
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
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
                ctx.moveTo(3, 2)
                ctx.lineTo(7.2, 6)
                ctx.lineTo(3, 10)
                ctx.stroke()
            }
        }

        MouseArea {
            id: arowMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: arow.triggered()
        }
    }

    function uiStyleLabel(id) {
        switch (id) {
        case "auto": return "Auto"
        case "ios": return "iOS"
        case "ipados": return "iPadOS"
        case "tvos": return "tvOS"
        default: return "macOS"
        }
    }

    function fontLabel(id) {
        switch (id) {
        case "system": return "System"
        case "rounded": return "Rounded"
        case "serif": return "Serif"
        case "mono": return "Mono"
        default: return "SF Pro"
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

    // Appearance
    SectionHeading { text: "Appearance" }

    Item {
        width: parent.width
        implicitHeight: appearanceGroup.implicitHeight + 24

        Rectangle {
            id: appearanceGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: appearanceCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: appearanceCol
                width: parent.width

                MenuRow {
                    label: "Layout"
                    valueText: root.uiStyleLabel(root.appWindow.uiStyle)
                    options: [
                        { label: "Auto", value: "auto" },
                        { label: "macOS", value: "macos" },
                        { label: "iOS", value: "ios" },
                        { label: "iPadOS", value: "ipados" },
                        { label: "tvOS", value: "tvos" }
                    ]
                    onPicked: function (v) { root.appWindow.uiStyle = v }
                }

                Divider {}

                MenuRow {
                    label: "Theme"
                    valueText: root.sheetTheme === "light" ? "Light" : "Dark"
                    options: [
                        { label: "Dark", value: "dark" },
                        { label: "Light", value: "light" }
                    ]
                    onPicked: function (v) { root.appWindow.uiTheme = v }
                }

                Divider {}

                SwitchRow {
                    label: "Liquid Glass"
                    checked: root.appWindow.liquidGlass
                    onToggled: function (next) { root.appWindow.liquidGlass = next }
                }
            }
        }
    }

    // Typography
    SectionHeading { text: "Typography" }

    Item {
        width: parent.width
        implicitHeight: typoGroup.implicitHeight + 24

        Rectangle {
            id: typoGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: typoCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: typoCol
                width: parent.width

                MenuRow {
                    label: "Font"
                    valueText: root.fontLabel(appSettings.fontFamily)
                    options: [
                        { label: "SF Pro", value: "sf-pro" },
                        { label: "System", value: "system" },
                        { label: "Rounded", value: "rounded" },
                        { label: "Serif", value: "serif" },
                        { label: "Mono", value: "mono" }
                    ]
                    onPicked: function (v) { appSettings.fontFamily = v }
                }

                Divider {}

                MenuRow {
                    label: "Font weight"
                    valueText: root.weightLabel(appSettings.lyricsWeight)
                    options: [
                        { label: "Regular", value: 400 },
                        { label: "Medium", value: 500 },
                        { label: "Bold", value: 700 },
                        { label: "Heavy", value: 800 }
                    ]
                    onPicked: function (v) { appSettings.lyricsWeight = v }
                }

                Divider {}

                MenuRow {
                    label: "Lyric case"
                    valueText: root.caseLabel(appSettings.lyricsTextCase)
                    options: [
                        { label: "Original", value: "original" },
                        { label: "UPPERCASE", value: "uppercase" },
                        { label: "lowercase", value: "lowercase" }
                    ]
                    onPicked: function (v) { appSettings.lyricsTextCase = v }
                }

                Divider {}

                SliderRow {
                    label: "Text size"
                    value: appSettings.lyricsFontVh
                    minValue: 3.5
                    maxValue: 8.0
                    stepSize: 0.05
                    onEdited: function (v) { appSettings.lyricsFontVh = v }
                }

                Divider {}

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
    }

    // Window
    SectionHeading { text: "Window" }

    Item {
        width: parent.width
        implicitHeight: windowGroup.implicitHeight + 24

        Rectangle {
            id: windowGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: windowCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: windowCol
                width: parent.width

                SwitchRow {
                    label: "Keep window on top"
                    checked: root.appWindow.pinned
                    onToggled: function (next) { root.appWindow.setPinned(next) }
                }

                Divider {}

                SwitchRow {
                    label: "Show lyrics"
                    checked: root.appWindow.lyricsVisible
                    onToggled: function (next) { root.appWindow.lyricsVisible = next }
                }
            }
        }
    }

    // Backdrop (macOS audio-reactive loudness tap; hidden on Android)
    SectionHeading {
        visible: Qt.platform.os !== "android"
        text: "Backdrop"
    }

    Item {
        visible: Qt.platform.os !== "android"
        width: parent.width
        implicitHeight: visible ? (backdropGroup.implicitHeight + 24) : 0

        Rectangle {
            id: backdropGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: backdropCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: backdropCol
                width: parent.width

                SwitchRow {
                    visible: wallpaperHost.supported
                        && Qt.platform.os !== "android" && Qt.platform.os !== "ios"
                    label: "Use as desktop wallpaper"
                    checked: appSettings.desktopWallpaper
                    onToggled: function (next) { appSettings.desktopWallpaper = next }
                }

                Divider {
                    visible: wallpaperHost.supported
                        && Qt.platform.os !== "android" && Qt.platform.os !== "ios"
                }

                SwitchRow {
                    label: "Backdrop pulse"
                    checked: appSettings.backdropPulse
                    onToggled: function (next) { appSettings.backdropPulse = next }
                }

                Divider {}

                SliderRow {
                    label: "Pulse amount"
                    value: appSettings.loudnessGain
                    minValue: 0.0
                    maxValue: 1.0
                    stepSize: 0.01
                    onEdited: function (v) { appSettings.loudnessGain = v }
                }
            }
        }
    }

    // Artwork
    SectionHeading { text: "Artwork" }

    Item {
        width: parent.width
        implicitHeight: artworkGroup.implicitHeight + 24

        Rectangle {
            id: artworkGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: artworkCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: artworkCol
                width: parent.width

                SwitchRow {
                    label: "Animated covers"
                    checked: appSettings.animatedCovers
                    onToggled: function (next) { appSettings.animatedCovers = next }
                }

                Divider {}

                SwitchRow {
                    label: "Immersive artwork"
                    checked: appSettings.bleedArtwork
                    onToggled: function (next) { appSettings.bleedArtwork = next }
                }
            }
        }
    }

    // Lyrics
    SectionHeading { text: "Lyrics" }

    Item {
        width: parent.width
        implicitHeight: lyricsGroup.implicitHeight + 24

        Rectangle {
            id: lyricsGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: lyricsCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: lyricsCol
                width: parent.width

                SwitchRow {
                    label: "Line blur"
                    checked: appSettings.lineBlur
                    onToggled: function (next) { appSettings.lineBlur = next }
                }

                Divider {}

                SwitchRow {
                    label: "Line scale"
                    checked: appSettings.lineScale
                    onToggled: function (next) { appSettings.lineScale = next }
                }

                Divider {}

                SwitchRow {
                    label: "Line fade transition"
                    checked: appSettings.lineFadeTransition
                    onToggled: function (next) { appSettings.lineFadeTransition = next }
                }

                Divider {}

                SwitchRow {
                    label: "Enhanced line contrast"
                    checked: appSettings.enhancedLineContrast
                    onToggled: function (next) { appSettings.enhancedLineContrast = next }
                }

                Divider {}

                SwitchRow {
                    label: "Fade completed lines"
                    checked: appSettings.fadeCompletedLines
                    onToggled: function (next) { appSettings.fadeCompletedLines = next }
                }

                Divider {}

                SwitchRow {
                    label: "Swap pronunciation & lyrics"
                    checked: appSettings.swapPronunciation
                    onToggled: function (next) { appSettings.swapPronunciation = next }
                }

                Divider {}

                SwitchRow {
                    label: "Animate pronunciation"
                    checked: appSettings.animatePronunciation
                    onToggled: function (next) { appSettings.animatePronunciation = next }
                }

                Divider {}

                SwitchRow {
                    label: "Accelerate karaoke fill"
                    checked: appSettings.accelerateFill
                    onToggled: function (next) { appSettings.accelerateFill = next }
                }

                Divider {}

                SliderRow {
                    label: "Lyrics timing offset"
                    value: appSettings.lyricsOffsetMs
                    minValue: -2000
                    maxValue: 2000
                    stepSize: 50
                    valueText: root.formatOffset(appSettings.lyricsOffsetMs)
                    onEdited: function (v) { appSettings.lyricsOffsetMs = Math.round(v) }
                }

                Divider {}

                SwitchRow {
                    label: "Tap lyric to seek"
                    checked: appSettings.tapToSeek
                    onToggled: function (next) { appSettings.tapToSeek = next }
                }
            }
        }
    }

    SectionHeading { text: "Lyrics Providers" }

    Item {
        width: parent.width
        implicitHeight: providerGroup.implicitHeight + providerHint.implicitHeight + 14

        Rectangle {
            id: providerGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: providerCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: providerCol
                width: parent.width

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
                        Text {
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

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.leftMargin: 20
                            anchors.rightMargin: 20
                            height: 0.5
                            color: root.separatorColor
                        }
                    }
                }

                ActionRow {
                    label: "Reset providers"
                    roundBottom: true
                    onTriggered: appSettings.resetLyricsProviders()
                }
            }
        }

        Text {
            id: providerHint
            anchors.top: providerGroup.bottom
            anchors.left: providerGroup.left
            anchors.right: providerGroup.right
            leftPadding: 18
            rightPadding: 18
            topPadding: 7
            text: "Lyrics are fetched from enabled providers in this order. Use the arrows to change priority."
            color: root.inkColor
            opacity: 0.66
            font.family: root.theme.fontFamily
            font.pixelSize: 13
            wrapMode: Text.WordWrap
        }
    }

    // Cache
    SectionHeading { text: "Cache" }

    Item {
        width: parent.width
        implicitHeight: cacheGroup.implicitHeight + 24

        Rectangle {
            id: cacheGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: cacheCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: cacheCol
                width: parent.width

                ActionRow {
                    label: "Open cache folder"
                    roundTop: true
                    onTriggered: appSettings.openCacheFolder()
                }

                Divider {}

                ActionRow {
                    label: "Clear cache"
                    destructive: true
                    roundBottom: true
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
        }
    }

    // About
    Item {
        id: versionRow
        visible: false
        readonly property string label: "Version"
        readonly property string tvValue: updateChecker.currentVersion
    }
    SectionHeading { text: "About" }

    // Inline Software Update card + tvOS About rows matching UpdateSheet design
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
        list.push(checkUpdatesRow)
        return list
    }

    Item {
        visible: updateChecker.updateAvailable
        width: parent.width
        implicitHeight: visible ? (settingsUpdateCard.implicitHeight + 14) : 0

        UpdateCard {
            id: settingsUpdateCard
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            theme: root.theme
            isDark: root.isDark
            inkColor: root.inkColor
            accentColor: root.accentColor
            cardColor: root.groupBgColor
            showLater: false
            onUpdateClicked: updateChecker.startUpdate()
            onLearnMoreClicked: updateChecker.openReleasePage()
        }
    }

    Item {
        width: parent.width
        implicitHeight: aboutGroup.implicitHeight + 24

        Rectangle {
            id: aboutGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: aboutCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: aboutCol
                width: parent.width

                Item {
                    width: parent.width
                    height: 52

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 20
                        text: "Version"
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.Normal
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                        anchors.rightMargin: 20
                        text: versionRow.tvValue
                        color: root.inkColor
                        opacity: 0.55
                        font.family: root.theme.fontFamily
                        font.pixelSize: 15
                        font.weight: Font.Normal
                    }
                }

                Divider {}

                ActionRow {
                    id: checkUpdatesRow
                    label: updateChecker.checking ? "Checking for updates…" : "Check for updates"
                    tvValue: updateChecker.checking
                        ? "Checking…"
                        : (updateChecker.updateAvailable ? ("v" + updateChecker.version) : "")
                    opacity: updateChecker.checking ? 0.55 : 1.0
                    roundBottom: true
                    onTriggered: {
                        if (!updateChecker.checking)
                            updateChecker.check(true)
                    }
                }
            }
        }
    }

    // Reset
    SectionHeading { text: "Reset" }

    Item {
        width: parent.width
        implicitHeight: resetGroup.implicitHeight + 24

        Rectangle {
            id: resetGroup
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            implicitHeight: resetCol.implicitHeight
            radius: 26
            color: root.groupBgColor
            antialiasing: true

            Column {
                id: resetCol
                width: parent.width

                ActionRow {
                    label: "Reset settings"
                    destructive: true
                    roundTop: true
                    roundBottom: true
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
                                    root.showStatus("Settings reset to defaults")
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    // Subtle inline status feedback for Cache / Reset actions
    Text {
        visible: root.statusToast.length > 0
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        bottomPadding: 16
        text: root.statusToast
        color: root.inkColor
        opacity: 0.65
        font.family: root.theme.fontFamily
        font.pixelSize: 13
        font.weight: Font.Medium
    }
}
