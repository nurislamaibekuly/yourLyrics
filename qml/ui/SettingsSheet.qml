pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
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
            { title: "Window", rows: windowCol.children },
            { title: "Backdrop", rows: backdropCol.children },
            { title: "Artwork", rows: artworkCol.children },
            { title: "Lyrics", rows: lyricsCol.children },
            { title: "Lyrics Providers", rows: providerCol.children },
            { title: "Cache", rows: cacheCol.children },
            { title: "About", rows: aboutSectionRows },
            { title: "Reset", rows: resetCol.children }
        ]
        return list
    }
    readonly property var remoteRows: {
        const result = []
        for (const section of sections) {
            for (let i = 0; i < section.rows.length; ++i) {
                const row = section.rows[i]
                if (row.remoteAction && !row.unsupported)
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
        if (!tvView && showingSubPage)
            popSubPage()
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
        // Not offered on this platform: left out of the TV list as well.
        property bool unsupported: false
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

    // Pushes a sub-page inside the sheet (iOS navigation style).
    component PageRow: SettingsRow {
        id: prow
        property string valueText: ""
        property var options: []
        property bool roundTop: false
        property bool roundBottom: false
        signal picked(var value)
        signal opened()
        tvValue: valueText

        function adjust(direction) {
            const i = options.findIndex(o => o.label === valueText)
            const next = root.clamp(i + direction, 0, options.length - 1)
            if (next !== i)
                picked(options[next].value)
        }
        onRemoteAction: {
            const i = options.findIndex(o => o.label === valueText)
            picked(options[(i + 1) % options.length].value)
        }

        width: parent.width
        height: 52

        Rectangle {
            anchors.fill: parent
            topLeftRadius: prow.roundTop ? 26 : 0
            topRightRadius: prow.roundTop ? 26 : 0
            bottomLeftRadius: prow.roundBottom ? 26 : 0
            bottomRightRadius: prow.roundBottom ? 26 : 0
            color: prowMouse.pressed
                ? (root.isDark ? "#26ffffff" : "#18000000")
                : "transparent"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.right: prowValue.left
            anchors.rightMargin: 12
            text: prow.label
            color: root.inkColor
            font.family: root.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.Normal
            elide: Text.ElideRight
        }

        Text {
            id: prowValue
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: prowChevron.left
            anchors.rightMargin: 7
            text: prow.valueText
            color: root.inkColor
            opacity: 0.55
            font.family: root.theme.fontFamily
            font.pixelSize: 15
            font.weight: Font.Normal
        }

        Canvas {
            id: prowChevron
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
            id: prowMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: prow.opened()
        }
    }

    // Selectable option on a sub-page, with a checkmark when selected.
    component CheckRow: Item {
        id: crow
        property string label: ""
        property bool checked: false
        property bool roundTop: false
        property bool roundBottom: false
        signal triggered()

        width: parent.width
        height: 52

        Rectangle {
            anchors.fill: parent
            topLeftRadius: crow.roundTop ? 26 : 0
            topRightRadius: crow.roundTop ? 26 : 0
            bottomLeftRadius: crow.roundBottom ? 26 : 0
            bottomRightRadius: crow.roundBottom ? 26 : 0
            color: crowMouse.pressed
                ? (root.isDark ? "#26ffffff" : "#18000000")
                : "transparent"
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 20
            text: crow.label
            color: root.inkColor
            font.family: root.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.Normal
        }

        Canvas {
            visible: crow.checked
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 20
            width: 16
            height: 14
            property color ink: root.accentColor
            onInkChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.strokeStyle = ink
                ctx.lineWidth = 2.2
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.beginPath()
                ctx.moveTo(2, 7.4)
                ctx.lineTo(6, 11.4)
                ctx.lineTo(14, 2.6)
                ctx.stroke()
            }
        }

        MouseArea {
            id: crowMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: crow.triggered()
        }
    }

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

    property string activeSubPage: "uiScale"

    function openSubPage(pageId, pageTitle) {
        activeSubPage = pageId
        if (pageId === "liquidGlass")
            previewFeed.contentY = previewFeed.initialScrollY
        root.pushSubPage(pageTitle)
    }

    function scaleLabel(v) {
        return Math.round(v * 100) + "%"
    }

    function glassAppearanceLabel() {
        if (!root.appWindow.liquidGlass)
            return "Off"
        return Math.round(appSettings.glassAppearance * 100) + "%"
    }

    function glassModeName(v) {
        if (!root.appWindow.liquidGlass) return "Off"
        if (v <= 0.15) return "Clear"
        if (v >= 0.85) return "Tinted"
        if (Math.abs(v - 0.5) < 0.03) return "Default"
        return Math.round(v * 100) + "%"
    }

    // Pushed sub-pages (UI Scaling & Liquid Glass) sharing SheetView's iOS push/pop transition
    subPageData: Item {
        width: parent ? parent.width : 0
        implicitHeight: root.activeSubPage === "liquidGlass"
            ? liquidGlassSubPage.implicitHeight
            : uiScaleSubPage.implicitHeight

        // --- UI Scaling sub-page ---
        Item {
            id: uiScaleSubPage
            visible: root.activeSubPage === "uiScale"
            width: parent.width
            implicitHeight: scaleGroup.implicitHeight + 24

            Rectangle {
                id: scaleGroup
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                implicitHeight: scaleCol.implicitHeight
                radius: 26
                color: root.groupBgColor
                antialiasing: true

                Column {
                    id: scaleCol
                    width: parent.width

                    Repeater {
                        model: root.uiScaleOptions

                        Column {
                            id: scaleOption
                            required property var modelData
                            required property int index
                            width: scaleCol.width

                            Divider { visible: scaleOption.index > 0 }

                            CheckRow {
                                label: scaleOption.modelData.label
                                checked: Math.abs(appSettings.uiScale - scaleOption.modelData.value) < 0.001
                                roundTop: scaleOption.index === 0
                                roundBottom: scaleOption.index === root.uiScaleOptions.length - 1
                                onTriggered: appSettings.uiScale = scaleOption.modelData.value
                            }
                        }
                    }
                }
            }
        }

        // --- Liquid Glass sub-page ---
        Column {
            id: liquidGlassSubPage
            visible: root.activeSubPage === "liquidGlass"
            width: parent.width
            spacing: 16
            bottomPadding: 24

            // Scrollable Apple Park photo feed with floating interactive Liquid Glass controls
            Item {
                id: glassPreviewWrapper
                width: parent.width
                height: 376

                Rectangle {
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

                                        Text {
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

                                            Rectangle {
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

                            Rectangle {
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

                            Rectangle {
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

                    Rectangle {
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

                Text {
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

            // Liquid Glass master toggle card
            Item {
                width: parent.width
                implicitHeight: glassToggleGroup.implicitHeight

                Rectangle {
                    id: glassToggleGroup
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 18
                    anchors.rightMargin: 18
                    implicitHeight: glassToggleRow.implicitHeight
                    radius: 26
                    color: root.groupBgColor
                    antialiasing: true

                    SwitchRow {
                        id: glassToggleRow
                        label: "Liquid Glass"
                        checked: root.appWindow.liquidGlass
                        onToggled: function (next) { root.appWindow.liquidGlass = next }
                    }
                }
            }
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

                PageRow {
                    label: "Liquid Glass"
                    valueText: root.glassAppearanceLabel()
                    options: root.glassPresetOptions
                    onPicked: function (v) {
                        if (v < 0) {
                            root.appWindow.liquidGlass = false
                        } else {
                            root.appWindow.liquidGlass = true
                            appSettings.glassAppearance = v
                        }
                    }
                    onOpened: root.openSubPage("liquidGlass", "Liquid Glass")
                }

                Divider {}

                PageRow {
                    label: "UI Scaling"
                    roundBottom: true
                    valueText: root.scaleLabel(appSettings.uiScale)
                    options: root.uiScaleOptions
                    onPicked: function (v) { appSettings.uiScale = v }
                    onOpened: root.openSubPage("uiScale", "UI Scaling")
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
                    visible: Qt.platform.os !== "android"
                    unsupported: Qt.platform.os === "android"
                    label: "Mini player"
                    checked: root.appWindow.miniPlayer
                    onToggled: function (next) { root.appWindow.setMiniPlayer(next) }
                }

                Divider { visible: Qt.platform.os !== "android" }

                SwitchRow {
                    label: "Show lyrics"
                    checked: root.appWindow.lyricsVisible
                    onToggled: function (next) { root.appWindow.lyricsVisible = next }
                }
            }
        }
    }

    // Backdrop (audio-reactive loudness tap on desktop & Android)
    SectionHeading {
        text: "Backdrop"
    }

    Item {
        width: parent.width
        implicitHeight: backdropGroup.implicitHeight + 24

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
                    label: "Explicit badge"
                    checked: appSettings.explicitBadge
                    onToggled: function (next) { appSettings.explicitBadge = next }
                }

                Divider {}

                SwitchRow {
                    label: "Explicit filter"
                    checked: appSettings.explicitFilter
                    onToggled: function (next) { appSettings.explicitFilter = next }
                }

                Divider {}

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
                    label: "Tight pronunciation spacing"
                    checked: appSettings.compactPronunciation
                    onToggled: function (next) { appSettings.compactPronunciation = next }
                }

                Divider {}

                SwitchRow {
                    label: "Pronunciation for English words"
                    checked: appSettings.pronounceLatinWords
                    onToggled: function (next) { appSettings.pronounceLatinWords = next }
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
    // Attribution required by the NOTICE file.
    Item {
        id: creditRow
        visible: false
        readonly property string label: "Made by"
        readonly property string tvValue: "nurislamaibekuly"
        readonly property string url: "https://github.com/nurislamaibekuly/yourLyrics"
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
        list.push(creditRow)
        list.push(replayHelloRow)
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
                    label: "yourLyrics by " + creditRow.tvValue
                    onTriggered: Qt.openUrlExternally(creditRow.url)
                }

                Divider {}

                ActionRow {
                    id: replayHelloRow
                    label: "Replay Hello"
                    onTriggered: root.appWindow.replayHello()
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
