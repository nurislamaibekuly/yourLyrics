pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "../solarium"

// Settings on a television, arranged like tvOS: a list on the right, and on the left what
// the focus is on. Sections with a symbol each open a page of their own; without one, every
// section is on a single page (lyrics info, software update).
//
// Section: { title, rows } or { title, symbol, tint, note, value(), preview, groups: [{ title, rows }] }
Item {
    id: root

    required property var theme
    required property var sections
    property string headingTitle: "Settings"
    property string status: ""
    property Item backdropSource: null
    signal closeRequested()

    objectName: "tvSettingsView"

    readonly property real unit: Math.max(0.72, Math.min(width / 1200, height / 680, 1.8))
    readonly property bool paged: sections.length > 0 && sections[0].symbol !== undefined

    // 0 the categories, 1 one of them, 2 the choices for a setting.
    property int depth: paged ? 0 : 1
    readonly property int topDepth: paged ? 0 : 1
    property real position: depth
    Behavior on position { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
    readonly property SettingsList activeList: depth === 0 ? categoryList : depth === 1 ? settingsList : optionList

    property string openTitle: ""
    property var optionRow: null
    readonly property var shownSections: sections.filter(section => shownRows(section).length > 0)
    readonly property var openSection: shownSections.find(section => section.title === openTitle) || null
    readonly property string focusedTitle: {
        if (!paged)
            return ""
        if (depth > 0)
            return openTitle
        const entry = categoryList.entries[categoryList.currentIndex]
        return entry ? entry.section.title : ""
    }

    property SettingsList pressedList: null
    property int pressedIndex: -1
    property bool remotePress: false
    property var pendingAction: null

    function groupsOf(section) {
        return section.groups || [{ title: section.title, rows: section.rows }]
    }
    function offered(row) {
        return row.label !== undefined && !row.unsupported
    }
    function shownRows(section) {
        const rows = []
        for (const group of groupsOf(section))
            for (let i = 0; i < group.rows.length; ++i)
                if (offered(group.rows[i]))
                    rows.push(group.rows[i])
        return rows
    }
    function entriesOf(list) {
        const result = []
        for (const section of list) {
            for (const group of groupsOf(section)) {
                const rows = []
                for (let i = 0; i < group.rows.length; ++i)
                    if (offered(group.rows[i]))
                        rows.push({ row: group.rows[i] })
                if (rows.length > 0 && group.title)
                    result.push({ title: group.title, heading: true })
                result.push(...rows)
            }
        }
        return result
    }

    Timer {
        id: minimumPressTime
        interval: 92
        onTriggered: if (root.pendingAction) root.finishPress()
    }

    onEnabledChanged: if (!enabled) cancelPress()

    function isActionable(entry) {
        return Boolean(entry && (entry.section || entry.option || (entry.row && entry.row.remoteAction)))
    }

    function select(list, index, direction = 1) {
        for (let preview = index + direction; preview >= 0 && preview < list.entries.length; preview += direction) {
            if (isActionable(list.entries[preview])) {
                list.revealSelection(index, preview)
                return
            }
        }
        list.revealSelection(index, index)
    }

    function moveProvider(list, row, direction) {
        const moved = row.movePriority(direction)
        if (!moved)
            return
        const index = list.entries.findIndex(entry => entry.row === moved)
        if (index >= 0)
            select(list, index, direction)
    }

    function activate(list, index) {
        const entry = list.entries[index]
        if (list === categoryList) {
            openTitle = entry.section.title
            settingsList.start()
            depth = 1
        } else if (list === optionList) {
            const row = optionRow
            back()
            row.picked(entry.option.value)
        } else if (entry.row.options) {
            optionRow = entry.row
            optionList.start(Math.max(0, optionRow.options.findIndex(option => option.label === optionRow.tvValue)))
            depth = 2
        } else if (!entry.row.adjust) {
            entry.row.remoteAction()
        }
    }

    function back() {
        cancelPress()
        if (depth <= topDepth)
            return false
        depth -= 1
        return true
    }

    function beginPress(list, index, remote) {
        cancelPress()
        pressedList = list
        pressedIndex = index
        remotePress = remote
        minimumPressTime.restart()
    }

    function releasePress(action) {
        pendingAction = action
        if (!minimumPressTime.running)
            finishPress()
    }

    function finishPress() {
        const action = pendingAction
        const stillSelected = pressedList === activeList && pressedIndex === activeList.currentIndex
        cancelPress()
        if (stillSelected)
            action()
    }

    function cancelPress() {
        minimumPressTime.stop()
        pendingAction = null
        pressedList = null
        pressedIndex = -1
        remotePress = false
    }

    function releaseRemotePress() {
        if (!remotePress || pendingAction)
            return
        const list = pressedList
        const index = pressedIndex
        releasePress(function () { root.activate(list, index) })
    }

    function navigate(key, accept, repeat) {
        // Keep quick sequences in order when a tap is still showing its minimum press feedback.
        if (!accept && key !== Qt.Key_Left && pendingAction) {
            finishPress()
            if (!enabled)
                return
        }
        const list = activeList
        const index = list.currentIndex
        const entry = list.entries[index]
        if (accept) {
            if (!repeat && !pressedList && isActionable(entry))
                beginPress(list, index, true)
            return
        }

        cancelPress()
        if (key === Qt.Key_Up || key === Qt.Key_Down) {
            const delta = key === Qt.Key_Up ? -1 : 1
            for (let i = index + delta; i >= 0 && i < list.entries.length; i += delta) {
                if (isActionable(list.entries[i])) {
                    select(list, i, delta)
                    break
                }
            }
        } else if ((key === Qt.Key_Left || key === Qt.Key_Right) && entry && entry.row && entry.row.movePriority) {
            moveProvider(list, entry.row, key === Qt.Key_Left ? -1 : 1)
        } else if ((key === Qt.Key_Left || key === Qt.Key_Right) && entry && entry.row && entry.row.adjust) {
            entry.row.adjust(key === Qt.Key_Left ? -1 : 1)
        } else if (!repeat && key === Qt.Key_Left) {
            back()
        } else if (!repeat && key === Qt.Key_Right && entry && (entry.section || entry.row && entry.row.options)) {
            beginPress(list, index, true)
            releaseRemotePress()
        }
    }

    Component.onCompleted: {
        categoryList.start()
        settingsList.start()
    }

    // The player behind is blurred and darkened by TvBlur; this settles it a little more.
    Rectangle {
        anchors.fill: parent
        color: "#24000000"
    }

    // --- Left: what the focus is on ---

    Item {
        id: sidebar
        width: parent.width * 0.43
        height: parent.height

        component Caption: Column {
            id: caption
            property string title: ""
            property string note: ""
            width: 330 * root.unit
            spacing: 7 * root.unit
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: caption.title
                color: "#ffffff"
                font.family: root.theme.fontFamily
                font.pixelSize: 34 * root.unit
                font.weight: Font.DemiBold
                wrapMode: Text.WordWrap
            }
            FadedText {
                width: parent.width
                visible: text.length > 0
                horizontalAlignment: Text.AlignHCenter
                text: caption.note
                color: "#ffffff"
                opacity: 0.62
                font.family: root.theme.fontFamily
                font.pixelSize: 17 * root.unit
                lineHeight: 1.16
                wrapMode: Text.WordWrap
            }
        }

        // One page for everything: the app itself.
        Column {
            visible: !root.paged
            anchors.centerIn: parent
            spacing: 24 * root.unit
            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 168 * root.unit
                height: width
                source: "qrc:/shared/icon.png"
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }
            Caption { title: root.headingTitle }
        }

        Repeater {
            model: root.paged ? root.shownSections : []
            Item {
                id: scene
                required property var modelData
                readonly property bool current: root.focusedTitle === modelData.title
                // Text and Lyrics show what their settings do.
                readonly property bool previews: Boolean(modelData.preview) && current && root.depth > 0
                anchors.fill: parent
                opacity: current ? 1 : 0
                visible: opacity > 0
                scale: 0.96 + 0.04 * opacity
                Behavior on opacity { NumberAnimation { duration: scene.current ? 280 : 160; easing.type: Easing.InOutQuad } }

                Column {
                    anchors.centerIn: parent
                    spacing: 24 * root.unit

                    Item {
                        id: picture
                        anchors.horizontalCenter: parent.horizontalCenter
                        property real open: scene.previews ? 1 : 0
                        Behavior on open { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
                        width: (148 + 232 * open) * root.unit
                        height: (148 + 72 * open) * root.unit

                        SoftShadow {
                            anchors.fill: tile
                            visible: tile.opacity > 0
                            opacity: tile.opacity
                            offsetY: 10 * root.unit
                            radius: tile.radius
                            blur: 34 * root.unit
                            color: "#59000000"
                        }
                        SmoothRect {
                            id: tile
                            anchors.centerIn: parent
                            width: 148 * root.unit
                            height: width
                            radius: width * 0.235
                            opacity: Math.max(0, 1 - 2 * picture.open)
                            visible: opacity > 0
                            color: scene.modelData.tint
                            antialiasing: true

                            Image {
                                anchors.centerIn: parent
                                width: parent.width * 0.74
                                height: width
                                source: "qrc:/icons/" + scene.modelData.symbol + ".png"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                            }
                        }
                        Loader {
                            anchors.fill: parent
                            active: Boolean(scene.modelData.preview) && picture.open > 0
                            opacity: Math.max(0, 2 * picture.open - 1)
                            sourceComponent: LyricsPreview {
                                theme: root.theme
                                backdropSource: root.backdropSource
                                radius: 26 * root.unit
                            }
                        }
                    }
                    Caption {
                        anchors.horizontalCenter: parent.horizontalCenter
                        title: scene.modelData.title
                        note: scene.modelData.note || ""
                    }
                }
            }
        }

        // For a mouse. A remote has its own button.
        Rectangle {
            visible: !appSettings.isAndroidTv
            x: 44 * root.unit
            y: 40 * root.unit
            width: 42 * root.unit
            height: width
            radius: width / 2
            color: backMouse.pressed ? "#5cffffff" : backMouse.containsMouse ? "#40ffffff" : "#1fffffff"
            Behavior on color { ColorAnimation { duration: 140 } }
            Accessible.role: Accessible.Button
            Accessible.name: "Back"

            Cue { anchors.centerIn: parent; kind: "left"; ink: "#ffffff"; opacity: 0.9 }

            MouseArea {
                id: backMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (!root.back()) root.closeRequested()
            }
        }

        FadedText {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 46 * root.unit
            width: Math.min(implicitWidth, parent.width - 60 * root.unit)
            text: root.status
            color: "#ffffff"
            opacity: 0.8
            font.family: root.theme.fontFamily
            font.pixelSize: 17 * root.unit
            elide: Text.ElideRight
        }
    }

    // --- Right: the lists ---

    Item {
        id: pageArea
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.rightMargin: 52 * root.unit
        anchors.top: parent.top
        anchors.bottom: parent.bottom

        component PageLayer: Item {
            required property int level
            readonly property real away: level - root.position
            anchors.fill: parent
            opacity: Math.max(0, 1 - 1.7 * Math.abs(away))
            visible: opacity > 0
            enabled: root.depth === level
            transform: Translate { x: 90 * root.unit * away }
        }

        PageLayer {
            level: 0
            SettingsList {
                id: categoryList
                objectName: "tvSettingsCategories"
                entries: root.paged ? root.shownSections.map(section => ({ title: section.title, section: section })) : []
            }
        }
        PageLayer {
            level: 1
            SettingsList {
                id: settingsList
                objectName: "tvSettingsList"
                entries: root.paged ? (root.openSection ? root.entriesOf([root.openSection]) : []) : root.entriesOf(root.sections)
            }
        }
        PageLayer {
            level: 2
            SettingsList {
                id: optionList
                objectName: "tvSettingsOptions"
                entries: root.optionRow
                    ? root.optionRow.options.map(option => ({ title: option.label, option: option })) : []
                optionSetting: root.optionRow
            }
        }
    }

    component Cue: Canvas {
        property string kind: ""
        property color ink: "#ffffff"
        width: visible ? 16 * root.unit : 0
        height: 16 * root.unit
        onInkChanged: requestPaint()
        onKindChanged: requestPaint()
        onWidthChanged: requestPaint()
        onPaint: {
            const shapes = { left: [[0.64, 0.2], [0.34, 0.5], [0.64, 0.8]], right: [[0.36, 0.2], [0.66, 0.5], [0.36, 0.8]],
                up: [[0.2, 0.64], [0.5, 0.34], [0.8, 0.64]], down: [[0.2, 0.36], [0.5, 0.66], [0.8, 0.36]],
                check: [[0.16, 0.54], [0.4, 0.78], [0.86, 0.24]] }
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            const shape = shapes[kind]
            if (!shape)
                return
            ctx.strokeStyle = ink
            ctx.lineWidth = 2.1 * root.unit
            ctx.lineCap = "round"
            ctx.lineJoin = "round"
            ctx.beginPath()
            shape.forEach((p, i) => i ? ctx.lineTo(p[0] * width, p[1] * height) : ctx.moveTo(p[0] * width, p[1] * height))
            ctx.stroke()
        }
    }

    component SettingsList: ListView {
        id: pageList

        required property var entries
        property var optionSetting: null
        // Short lists sit in the middle, level with what is on the left.
        readonly property real margin: {
            let content = optionSetting ? 58 : -6
            for (const entry of entries) {
                if (entry.row && entry.row.updateCard)
                    return 54 * root.unit
                content += (entry.heading ? 40 : 46) + 6
            }
            return Math.max(54 * root.unit, (height - content * root.unit) / 2)
        }
        readonly property real fadeFraction: Math.min(0.2, 52 * root.unit / Math.max(1, height))

        // Where the focus belongs, kept while the rows are made again or the window changes.
        property int kept: -1
        property var keptRow: null
        property bool closing: false
        Component.onDestruction: closing = true

        function start(index = -1) {
            keptRow = null
            kept = index >= 0 ? index : entries.findIndex(entry => root.isActionable(entry))
            restore()
        }
        function restore() {
            if (closing || entries.length === 0 || height <= 0)
                return
            let index = keptRow ? entries.findIndex(entry => entry.row === keptRow) : -1
            if (index < 0)
                index = Math.max(0, Math.min(entries.length - 1, kept))
            while (index > 0 && !root.isActionable(entries[index]))
                --index
            if (!root.isActionable(entries[index]))
                index = Math.max(0, entries.findIndex(entry => root.isActionable(entry)))
            forceLayout()
            const first = entries.findIndex(entry => root.isActionable(entry))
            root.select(pageList, index)
            scrollAnimation.complete()
            if (index <= first)
                positionViewAtBeginning()
        }
        onEntriesChanged: Qt.callLater(restore)
        onHeightChanged: Qt.callLater(restore)

        function revealSelection(index, previewIndex) {
            scrollAnimation.stop()
            cancelFlick()
            const start = contentY
            currentIndex = index
            kept = index
            keptRow = entries[index] && entries[index].row || null
            positionViewAtIndex(index, ListView.Contain)
            if (previewIndex !== index)
                positionViewAtIndex(previewIndex, ListView.Contain)

            const focused = currentItem
            const preview = itemAtIndex(previewIndex)
            if (!focused || !preview || !headerItem || !footerItem)
                return

            // Measure the real delegates so section headings count toward the preview. Both stay
            // clear of the faded edges.
            const edge = height * fadeFraction
            const focusedTop = focused.mapToItem(contentItem, 0, 0).y
            const previewTop = preview.mapToItem(contentItem, 0, 0).y
            const focusStart = focusedTop - edge
            const focusEnd = focusedTop + focused.height + edge
            const previewStart = Math.min(focusStart, previewTop - edge)
            const previewEnd = Math.max(focusEnd, previewTop + preview.height + edge)
            const fitsTogether = previewEnd - previewStart <= height
            const top = fitsTogether ? previewStart : focusStart
            const bottom = fitsTogether ? previewEnd : focusEnd
            const first = headerItem.y
            const last = Math.max(first, footerItem.y + footerItem.height - height)
            const target = Math.max(first, Math.min(last, Math.min(top, Math.max(start, bottom - height))))
            contentY = Math.max(first, Math.min(last, start))
            if (Math.abs(target - contentY) > 0.5) {
                scrollAnimation.from = contentY
                scrollAnimation.to = target
                scrollAnimation.start()
            }
        }

        anchors.fill: parent
        clip: true
        spacing: 6 * root.unit
        cacheBuffer: Math.round(260 * root.unit)
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        highlightFollowsCurrentItem: false
        model: entries

        onMovementStarted: scrollAnimation.stop()

        NumberAnimation {
            id: scrollAnimation
            target: pageList
            property: "contentY"
            duration: 420
            easing.type: Easing.OutCubic
        }

        layer.enabled: contentHeight > height + 1
        layer.smooth: true
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            maskEnabled: true
            maskSource: edgeMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }

        // Each end fades only while there is more that way.
        Rectangle {
            id: edgeMask
            parent: pageList.parent
            anchors.fill: pageList
            visible: false
            layer.enabled: true
            readonly property real above: pageList.headerItem
                ? Math.max(0, Math.min(1, (pageList.contentY - pageList.headerItem.y) / (40 * root.unit))) : 0
            readonly property real below: pageList.footerItem
                ? Math.max(0, Math.min(1, (pageList.footerItem.y + pageList.footerItem.height - pageList.height - pageList.contentY) / (40 * root.unit))) : 0
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(1, 1, 1, 1 - edgeMask.above) }
                GradientStop { position: pageList.fadeFraction; color: "white" }
                GradientStop { position: 1 - pageList.fadeFraction; color: "white" }
                GradientStop { position: 1; color: Qt.rgba(1, 1, 1, 1 - edgeMask.below) }
            }
        }

        header: Item {
            width: pageList.width
            height: pageList.margin + (pageList.optionSetting ? 58 * root.unit : 0)

            Text {
                visible: pageList.optionSetting !== null
                anchors.left: parent.left
                anchors.leftMargin: 38 * root.unit
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 18 * root.unit
                text: pageList.optionSetting ? pageList.optionSetting.label : ""
                color: "#ffffff"
                font.family: root.theme.fontFamily
                font.pixelSize: 26 * root.unit
                font.weight: Font.DemiBold
            }
        }
        footer: Item { height: 54 * root.unit }

        delegate: Item {
            id: rowItem
            required property var modelData
            required property int index
            readonly property var setting: modelData.row || null
            readonly property var section: modelData.section || null
            readonly property bool heading: Boolean(modelData.heading)
            readonly property bool actionable: root.isActionable(modelData)
            readonly property bool adjustable: Boolean(setting && setting.adjust)
            readonly property bool reorderable: Boolean(setting && setting.movePriority)
            readonly property bool isUpdateCard: Boolean(setting && setting.updateCard)
            readonly property bool highlighted: actionable && ListView.isCurrentItem && root.activeList === pageList
            readonly property bool pressed: root.pressedList === pageList && root.pressedIndex === index
            property real focusAmount: highlighted ? 1 : 0
            property real pressAmount: pressed ? 1 : 0
            readonly property bool lit: focusAmount >= 0.48
            readonly property color ink: lit ? (setting && setting.destructive ? "#d70015" : "#000000")
                : (setting && setting.destructive ? "#ff8a84" : "#ffffff")
            width: ListView.view.width
            height: isUpdateCard
                ? (updateCardCol.implicitHeight + 34 * root.unit)
                : (heading ? 40 : 46) * root.unit
            z: focusAmount

            Behavior on focusAmount {
                NumberAnimation { duration: rowItem.highlighted ? 180 : 240; easing.type: Easing.OutCubic }
            }
            Behavior on pressAmount {
                NumberAnimation {
                    duration: rowItem.pressed ? 82 : 220
                    easing.type: Easing.OutCubic
                }
            }

            Item {
                id: surface
                objectName: "tvSettingsRowSurface"
                anchors.fill: parent
                anchors.leftMargin: 20 * root.unit
                anchors.rightMargin: anchors.leftMargin
                scale: 1 + 0.032 * rowItem.focusAmount * (1 - 0.8 * rowItem.pressAmount)
                readonly property real cornerRadius: (rowItem.isUpdateCard ? 24 : 17) * root.unit

                SoftShadow {
                    anchors.fill: parent
                    visible: rowItem.focusAmount > 0
                    opacity: rowItem.focusAmount * (1 - 0.5 * rowItem.pressAmount)
                    offsetY: 7 * root.unit
                    radius: surface.cornerRadius
                    blur: 22 * root.unit
                    color: "#66000000"
                }

                SmoothRect {
                    anchors.fill: parent
                    visible: !rowItem.heading
                    radius: surface.cornerRadius
                    color: rowMouse.containsMouse ? "#2effffff" : "#1affffff"
                    antialiasing: true

                    SmoothRect {
                        anchors.fill: parent
                        radius: surface.cornerRadius
                        opacity: rowItem.focusAmount
                        color: "#ffffff"
                        antialiasing: true
                    }
                }

                Column {
                    id: updateCardCol
                    visible: rowItem.isUpdateCard
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 18 * root.unit
                    anchors.rightMargin: 18 * root.unit
                    anchors.topMargin: 17 * root.unit
                    spacing: 12 * root.unit

                    Row {
                        width: parent.width
                        spacing: 14 * root.unit

                        Item {
                            width: 48 * root.unit
                            height: 48 * root.unit
                            anchors.verticalCenter: parent.verticalCenter

                            SmoothRect {
                                id: tvAppIconMask
                                anchors.fill: parent
                                radius: 12 * root.unit
                                color: "white"
                                antialiasing: true
                                visible: false
                                layer.enabled: true
                                layer.smooth: true
                            }

                            Image {
                                anchors.fill: parent
                                source: "qrc:/shared/update-icon.png"
                                sourceSize: Qt.size(96, 96)
                                fillMode: Image.PreserveAspectCrop
                                smooth: true
                                mipmap: true
                                layer.enabled: rowItem.isUpdateCard
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    maskEnabled: true
                                    maskSource: tvAppIconMask
                                    maskThresholdMin: 0.5
                                    maskSpreadAtMin: 1.0
                                }
                            }

                            SmoothRect {
                                anchors.fill: parent
                                radius: 12 * root.unit
                                color: "transparent"
                                border.width: 0.5
                                border.color: "#2effffff"
                                antialiasing: true
                            }
                        }

                        Column {
                            width: parent.width - 62 * root.unit
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2 * root.unit

                            Text {
                                width: parent.width
                                text: rowItem.setting ? rowItem.setting.label : ""
                                color: "#ffffff"
                                font.family: root.theme.fontFamily
                                font.pixelSize: 21 * root.unit
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }

                            FadedText {
                                width: parent.width
                                text: rowItem.setting ? rowItem.setting.tvValue || "" : ""
                                color: "#ffffff"
                                opacity: 0.68
                                font.family: root.theme.fontFamily
                                font.pixelSize: 15 * root.unit
                                font.weight: Font.Normal
                                elide: Text.ElideRight
                            }
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 7 * root.unit

                        Repeater {
                            model: (rowItem.setting && rowItem.setting.noteBlocks) ? rowItem.setting.noteBlocks : []
                            delegate: FadedText {
                                required property var modelData
                                width: parent ? parent.width : 0
                                text: modelData.kind === "bullet" ? ("•  " + modelData.text) : modelData.text
                                color: "#ffffff"
                                opacity: modelData.kind === "heading" ? 0.96 : 0.82
                                font.family: root.theme.fontFamily
                                font.pixelSize: (modelData.kind === "heading" ? 16 : 15) * root.unit
                                font.weight: modelData.kind === "heading" ? Font.DemiBold : Font.Normal
                                lineHeight: 1.35
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }

                SmoothRect {
                    id: badge
                    visible: rowItem.section !== null
                    anchors.left: parent.left
                    anchors.leftMargin: 11 * root.unit
                    anchors.verticalCenter: parent.verticalCenter
                    width: visible ? 30 * root.unit : 0
                    height: width
                    radius: 8.5 * root.unit
                    color: rowItem.section ? rowItem.section.tint : "transparent"
                    antialiasing: true
                    Image {
                        anchors.centerIn: parent
                        width: 24 * root.unit
                        height: width
                        source: rowItem.section ? "qrc:/icons/" + rowItem.section.symbol + ".png" : ""
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                    }
                }

                FadedText {
                    visible: !rowItem.isUpdateCard
                    anchors.left: badge.visible ? badge.right : parent.left
                    anchors.leftMargin: (badge.visible ? 13 : 18) * root.unit
                    anchors.right: details.left
                    anchors.rightMargin: 14 * root.unit
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: rowItem.heading ? 7 * root.unit : 0
                    text: (rowItem.setting ? rowItem.setting.label : rowItem.modelData.title) || ""
                    color: rowItem.ink
                    opacity: rowItem.heading ? 0.6 : 1
                    font.family: root.theme.fontFamily
                    font.pixelSize: (rowItem.heading ? 16 : 21) * root.unit
                    font.weight: rowItem.heading ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                }

                Row {
                    id: details
                    visible: !rowItem.isUpdateCard && !rowItem.heading
                    anchors.right: parent.right
                    anchors.rightMargin: 16 * root.unit
                    anchors.verticalCenter: parent.verticalCenter
                    height: parent.height
                    spacing: 9 * root.unit

                    Cue {
                        id: leftCue
                        anchors.verticalCenter: parent.verticalCenter
                        visible: rowItem.adjustable || rowItem.reorderable
                        kind: rowItem.reorderable ? "up" : "left"
                        ink: rowItem.ink
                        opacity: rowItem.reorderable && !rowItem.setting.canMoveUp ? 0.25 : rowItem.lit ? 0.8 : 0.45
                    }

                    // How far along a slider is.
                    Item {
                        visible: rowItem.adjustable && rowItem.setting.maxValue !== undefined
                        anchors.verticalCenter: parent.verticalCenter
                        width: 110 * root.unit
                        height: 6 * root.unit
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: Qt.alpha(rowItem.ink, rowItem.lit ? 0.16 : 0.24)
                        }
                        Rectangle {
                            readonly property real part: parent.visible
                                ? Math.max(0, Math.min(1, (rowItem.setting.value - rowItem.setting.minValue)
                                    / Math.max(0.0001, rowItem.setting.maxValue - rowItem.setting.minValue))) : 0
                            width: height + (parent.width - height) * part
                            height: parent.height
                            radius: height / 2
                            color: rowItem.ink
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        }
                    }

                    FadedText {
                        id: valueLabel
                        anchors.verticalCenter: parent.verticalCenter
                        visible: text.length > 0
                        width: Math.min(implicitWidth, surface.width * 0.48)
                        horizontalAlignment: Text.AlignRight
                        text: rowItem.setting ? rowItem.setting.tvValue || ""
                            : rowItem.section && rowItem.section.value ? rowItem.section.value() || "" : ""
                        color: rowItem.lit ? "#5c5c61" : rowItem.ink
                        opacity: rowItem.lit ? 1 : 0.6
                        font.family: root.theme.fontFamily
                        font.pixelSize: 19 * root.unit
                        elide: Text.ElideRight
                    }

                    Cue {
                        id: cue
                        anchors.verticalCenter: parent.verticalCenter
                        visible: kind.length > 0
                        kind: rowItem.reorderable ? "down"
                            : rowItem.section || rowItem.adjustable || (rowItem.setting && rowItem.setting.options) ? "right"
                            : (rowItem.modelData.option && pageList.optionSetting
                                && rowItem.modelData.option.label === pageList.optionSetting.tvValue) ? "check" : ""
                        ink: rowItem.ink
                        opacity: rowItem.reorderable && !rowItem.setting.canMoveDown ? 0.25
                            : kind === "check" ? 1 : rowItem.lit ? 0.8 : 0.45
                    }
                }
            }

            MouseArea {
                id: rowMouse
                anchors.fill: parent
                enabled: rowItem.actionable
                hoverEnabled: enabled
                cursorShape: Qt.PointingHandCursor
                onPressed: {
                    pageList.currentIndex = rowItem.index
                    pageList.kept = rowItem.index
                    pageList.keptRow = rowItem.setting
                    root.beginPress(pageList, rowItem.index, false)
                }
                onCanceled: {
                    if (!root.remotePress && rowItem.pressed)
                        root.cancelPress()
                }
                onReleased: function (mouse) {
                    if (!root.remotePress && rowItem.pressed
                        && (mouse.x < 0 || mouse.x > width || mouse.y < 0 || mouse.y > height))
                        root.cancelPress()
                }
                onClicked: function (mouse) {
                    if (!rowItem.pressed || root.remotePress)
                        return
                    const index = rowItem.index
                    const setting = rowItem.setting
                    const left = leftCue.mapToItem(rowMouse, leftCue.width / 2, 0).x
                    const right = cue.mapToItem(rowMouse, cue.width / 2, 0).x
                    const direction = mouse.x <= (left + right) / 2 ? -1 : 1
                    const move = rowItem.reorderable && Math.abs(mouse.x - (direction < 0 ? left : right)) <= 14 * root.unit
                    root.releasePress(function () {
                        if (move)
                            root.moveProvider(pageList, setting, direction)
                        else if (setting && setting.adjust)
                            setting.adjust(direction)
                        else
                            root.activate(pageList, index)
                    })
                }
            }
        }
    }
}
