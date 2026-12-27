pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window

Item {
    id: root

    required property var theme
    required property var sections
    property string headingTitle: "Settings"
    property string status: ""
    signal closeRequested()

    objectName: "tvSettingsView"
    property var optionRow: null
    property bool showingOptions: false
    property real pageProgress: showingOptions ? 1 : 0
    readonly property SettingsList activeList: showingOptions ? optionList : settingsList

    property SettingsList pressedList: null
    property int pressedIndex: -1
    property bool remotePress: false
    property var pendingAction: null

    readonly property real unit: Math.max(0.72, Math.min(width / 1200, height / 680, 1.8))
    readonly property var settingsEntries: {
        const result = []
        for (const section of sections) {
            result.push({ title: section.title, heading: true })
            for (let i = 0; i < section.rows.length; ++i) {
                const row = section.rows[i]
                if (row.label !== undefined && !row.unsupported)
                    result.push({ row: row })
            }
        }
        return result
    }

    Behavior on pageProgress {
        NumberAnimation { duration: 480; easing.type: Easing.OutCubic }
    }

    Timer {
        id: minimumPressTime
        interval: 92
        onTriggered: if (root.pendingAction) root.finishPress()
    }

    onEnabledChanged: if (!enabled) cancelPress()

    function isActionable(entry) {
        return Boolean(entry && (entry.option || (entry.row && entry.row.remoteAction)))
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
        if (list === optionList) {
            const row = optionRow
            back()
            row.picked(entry.option.value)
        } else if (entry.row.options) {
            optionRow = entry.row
            optionList.forceLayout()
            const selected = optionRow.options.findIndex(option => option.label === optionRow.tvValue)
            select(optionList, Math.max(0, selected))
            showingOptions = true
        } else if (!entry.row.adjust) {
            entry.row.remoteAction()
        }
    }

    function back() {
        cancelPress()
        if (!showingOptions)
            return false
        showingOptions = false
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
        } else if (!repeat && key === Qt.Key_Right && entry && entry.row && entry.row.options) {
            beginPress(list, index, true)
            releaseRemotePress()
        }
    }

    Component.onCompleted: {
        const first = settingsEntries.findIndex(entry => isActionable(entry))
        select(settingsList, first >= 0 ? first : 1)
    }

    Rectangle {
        anchors.fill: parent
        color: "#74000000"
    }

    Item {
        id: sidebar
        width: parent.width * 0.43
        height: parent.height

        SmoothRect {
            width: Math.min(192 * root.unit, parent.width * 0.58)
            height: width
            radius: width * 0.24
            color: "#21ffffff"
            border.width: 1
            border.color: "#32ffffff"
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -35 * root.unit
            antialiasing: true

            Image {
                anchors.centerIn: parent
                width: parent.width * 0.77
                height: width
                source: "qrc:/shared/icon.png"
                fillMode: Image.PreserveAspectFit
                mipmap: true
            }

            Text {
                anchors.top: parent.bottom
                anchors.topMargin: 22 * root.unit
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.headingTitle
                color: "#ffffff"
                font.family: root.theme.fontFamily
                font.pixelSize: 38 * root.unit
                font.weight: Font.DemiBold
            }
        }

        Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: 48 * root.unit
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 37 * root.unit
            width: backLabel.implicitWidth + 27 * root.unit
            height: 34 * root.unit
            radius: height / 2
            color: backMouse.containsMouse ? "#46ffffff" : "#1fffffff"

            Text {
                id: backLabel
                anchors.centerIn: parent
                text: root.showingOptions ? "‹  Back" : "‹  Now playing"
                color: "#f5ffffff"
                font.family: root.theme.fontFamily
                font.pixelSize: 16 * root.unit
                font.weight: Font.Medium
                layer.enabled: true
                layer.smooth: true
                layer.textureSize: Qt.size(
                    Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
                    Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
                layer.effect: ShaderEffect {
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                }
            }

            MouseArea {
                id: backMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (!root.back()) root.closeRequested()
            }
        }
    }

    Item {
        id: pageArea
        anchors.left: sidebar.right
        anchors.right: parent.right
        anchors.rightMargin: 42 * root.unit
        anchors.top: parent.top
        anchors.bottom: parent.bottom

        Item {
            anchors.fill: parent
            opacity: 1 - root.pageProgress
            visible: opacity > 0
            enabled: !root.showingOptions
            transform: Translate { x: -40 * root.unit * root.pageProgress }

            SettingsList {
                id: settingsList
                objectName: "tvSettingsList"
                entries: root.settingsEntries
            }
        }

        Item {
            anchors.fill: parent
            opacity: root.pageProgress
            visible: opacity > 0
            enabled: root.showingOptions
            transform: Translate { x: 52 * root.unit * (1 - root.pageProgress) }

            SettingsList {
                id: optionList
                objectName: "tvSettingsOptions"
                entries: root.optionRow
                    ? root.optionRow.options.map(option => ({ title: option.label, option: option })) : []
                optionSetting: root.optionRow
            }
        }
    }

    component SettingsList: ListView {
        id: pageList

        required property var entries
        property var optionSetting: null
        readonly property real fadeFraction: Math.min(0.15, 16 * root.unit / Math.max(1, height))

        function revealSelection(index, previewIndex) {
            scrollAnimation.stop()
            cancelFlick()
            const start = contentY
            currentIndex = index
            positionViewAtIndex(index, ListView.Contain)
            if (previewIndex !== index)
                positionViewAtIndex(previewIndex, ListView.Contain)

            const focused = currentItem
            const preview = itemAtIndex(previewIndex)
            if (!focused || !preview || !headerItem || !footerItem)
                return

            // Measure the real delegates so section headings count toward the preview.
            const focusedTop = focused.mapToItem(contentItem, 0, 0).y
            const previewTop = preview.mapToItem(contentItem, 0, 0).y
            const focusStart = focusedTop - 9 * root.unit
            const focusEnd = focusedTop + focused.height + 9 * root.unit
            const previewStart = Math.min(focusStart, previewTop - 4 * root.unit)
            const previewEnd = Math.max(focusEnd, previewTop + preview.height + 4 * root.unit)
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
        spacing: 5 * root.unit
        cacheBuffer: Math.round(160 * root.unit)
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        highlightFollowsCurrentItem: false
        model: entries

        onMovementStarted: scrollAnimation.stop()

        NumberAnimation {
            id: scrollAnimation
            target: pageList
            property: "contentY"
            duration: 520
            easing.type: Easing.OutCubic
        }

        layer.enabled: contentHeight > height
        layer.effect: MultiEffect {
            autoPaddingEnabled: false
            maskEnabled: true
            maskSource: edgeMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }

        Rectangle {
            id: edgeMask
            parent: pageList.parent
            anchors.fill: pageList
            visible: false
            layer.enabled: true
            gradient: Gradient {
                GradientStop { position: 0; color: "#35ffffff" }
                GradientStop { position: pageList.fadeFraction; color: "white" }
                GradientStop { position: 1 - pageList.fadeFraction; color: "white" }
                GradientStop { position: 1; color: "#35ffffff" }
            }
        }

        header: Item {
            width: pageList.width
            height: 68 * root.unit

            Text {
                visible: pageList.optionSetting !== null
                anchors.left: parent.left
                anchors.leftMargin: Math.max(10 * root.unit, parent.width * 0.025) + 14 * root.unit
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6 * root.unit
                text: pageList.optionSetting ? pageList.optionSetting.label : ""
                color: "#ffffff"
                font.family: root.theme.fontFamily
                font.pixelSize: 26 * root.unit
                font.weight: Font.DemiBold
            }
        }
        footer: Item { height: 8 * root.unit }

        delegate: Item {
            id: rowItem
            required property var modelData
            required property int index
            readonly property var setting: modelData.row || null
            readonly property bool heading: Boolean(modelData.heading)
            readonly property bool actionable: root.isActionable(modelData)
            readonly property bool adjustable: Boolean(setting && setting.adjust)
            readonly property bool reorderable: Boolean(setting && setting.movePriority)
            readonly property bool isUpdateCard: Boolean(setting && setting.updateCard)
        readonly property bool highlighted: actionable && ListView.isCurrentItem
            readonly property bool pressed: root.pressedList === pageList && root.pressedIndex === index
            property real focusAmount: highlighted ? 1 : 0
            property real pressAmount: pressed ? 1 : 0
            readonly property color ink: focusAmount >= 0.48 ? "#131824"
                : (setting && setting.destructive ? "#ffaaa6" : "#ffffff")

            width: ListView.view.width
            height: isUpdateCard
                ? (updateCardCol.implicitHeight + 34 * root.unit)
                : ((heading ? (index === 0 ? 28 : 36) : 43) * root.unit)
            z: focusAmount

            Behavior on focusAmount {
                NumberAnimation { duration: 230; easing.type: Easing.OutCubic }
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
                anchors.leftMargin: Math.max(10 * root.unit, rowItem.width * 0.025)
                anchors.rightMargin: anchors.leftMargin
                scale: 1 + 0.01 * rowItem.focusAmount * (1 - rowItem.pressAmount)
                readonly property real cornerRadius: rowItem.isUpdateCard ? (22 * root.unit) : (height / 2)

                SmoothRect {
                    anchors.fill: parent
                    anchors.topMargin: 4 * root.unit * (1 - rowItem.pressAmount)
                    anchors.bottomMargin: -anchors.topMargin
                    visible: rowItem.focusAmount > 0
                    radius: surface.cornerRadius
                    color: Qt.rgba(0, 0, 0, 0.3 * rowItem.focusAmount)
                    antialiasing: true
                }

                SmoothRect {
                    anchors.fill: parent
                    visible: !rowItem.heading
                    radius: surface.cornerRadius
                    color: rowMouse.containsMouse ? "#34ffffff" : "#1fffffff"
                    antialiasing: true

                    SmoothRect {
                        anchors.fill: parent
                        radius: surface.cornerRadius
                        opacity: rowItem.focusAmount
                        color: "#f4f6ff"
                        antialiasing: true
                    }
                }

                // Rich Software Update card content matching UpdateSheet on tvOS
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
                                text: rowItem.setting ? rowItem.setting.tvValue : ""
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

                Text {
                    visible: !rowItem.isUpdateCard
                    anchors.left: parent.left
                    anchors.leftMargin: 14 * root.unit
                    anchors.right: valueLabel.left
                    anchors.rightMargin: (rowItem.adjustable || rowItem.reorderable ? 32 : 12) * root.unit
                    anchors.verticalCenter: parent.verticalCenter
                    text: rowItem.setting ? rowItem.setting.label
                        : rowItem.heading ? rowItem.modelData.title.toUpperCase() : rowItem.modelData.title
                    color: rowItem.heading ? "#b5ffffff" : rowItem.ink
                    font.family: root.theme.fontFamily
                    font.pixelSize: (rowItem.heading ? 14 : 21) * root.unit
                    font.weight: rowItem.heading || rowItem.highlighted ? Font.DemiBold : Font.Medium
                    elide: Text.ElideRight
                    layer.enabled: rowItem.heading
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
                        Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                    }
                }

                Canvas {
                    id: cue
                    readonly property string kind: rowItem.reorderable ? "down"
                        : (rowItem.adjustable || (rowItem.setting && rowItem.setting.options)) ? "right"
                        : (rowItem.modelData.option && pageList.optionSetting
                            && rowItem.modelData.option.label === pageList.optionSetting.tvValue) ? "check" : ""
                    visible: kind.length > 0
                    anchors.right: parent.right
                    anchors.rightMargin: 14 * root.unit
                    anchors.verticalCenter: parent.verticalCenter
                    width: visible ? 18 * root.unit : 0
                    height: 18 * root.unit
                    opacity: rowItem.reorderable && !rowItem.setting.canMoveDown ? 0.28 : 0.78
                    property color strokeColor: rowItem.ink
                    onStrokeColorChanged: requestPaint()
                    onKindChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        if (!kind.length) return
                        ctx.strokeStyle = strokeColor
                        ctx.lineWidth = Math.max(1.5, 2.2 * root.unit)
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        if (kind === "down") {
                            ctx.moveTo(width * 0.24, height * 0.36)
                            ctx.lineTo(width * 0.50, height * 0.64)
                            ctx.lineTo(width * 0.76, height * 0.36)
                        } else if (kind === "right") {
                            ctx.moveTo(width * 0.36, height * 0.22)
                            ctx.lineTo(width * 0.64, height * 0.50)
                            ctx.lineTo(width * 0.36, height * 0.78)
                        } else if (kind === "check") {
                            ctx.moveTo(width * 0.22, height * 0.52)
                            ctx.lineTo(width * 0.42, height * 0.72)
                            ctx.lineTo(width * 0.80, height * 0.30)
                        }
                        ctx.stroke()
                    }
                    layer.enabled: rowItem.focusAmount < 0.48 && visible
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
                        Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                    }
                }

                Text {
                    id: valueLabel
                    visible: !rowItem.isUpdateCard
                    anchors.right: cue.left
                    anchors.rightMargin: cue.visible ? 10 * root.unit : 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width * 0.52)
                    horizontalAlignment: Text.AlignRight
                    text: rowItem.setting ? rowItem.setting.tvValue : ""
                    color: rowItem.ink
                    opacity: 0.73
                    font.family: root.theme.fontFamily
                    font.pixelSize: 19 * root.unit
                    elide: Text.ElideRight
                    layer.enabled: rowItem.focusAmount < 0.48 && text.length > 0
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
                        Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
                    }
                }

                Canvas {
                    id: leftCue
                    readonly property string kind: rowItem.reorderable ? "up" : "left"
                    anchors.right: valueLabel.left
                    anchors.rightMargin: 10 * root.unit
                    anchors.verticalCenter: parent.verticalCenter
                    visible: rowItem.adjustable || rowItem.reorderable
                    width: visible ? 18 * root.unit : 0
                    height: 18 * root.unit
                    opacity: rowItem.reorderable && !rowItem.setting.canMoveUp ? 0.28 : 0.78
                    property color strokeColor: rowItem.ink
                    onStrokeColorChanged: requestPaint()
                    onKindChanged: requestPaint()
                    onWidthChanged: requestPaint()
                    onPaint: {
                        const ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.strokeStyle = strokeColor
                        ctx.lineWidth = Math.max(1.5, 2.2 * root.unit)
                        ctx.lineCap = "round"
                        ctx.lineJoin = "round"
                        ctx.beginPath()
                        if (kind === "up") {
                            ctx.moveTo(width * 0.24, height * 0.64)
                            ctx.lineTo(width * 0.50, height * 0.36)
                            ctx.lineTo(width * 0.76, height * 0.64)
                        } else {
                            ctx.moveTo(width * 0.64, height * 0.22)
                            ctx.lineTo(width * 0.36, height * 0.50)
                            ctx.lineTo(width * 0.64, height * 0.78)
                        }
                        ctx.stroke()
                    }
                    layer.enabled: rowItem.focusAmount < 0.48 && visible
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
                        Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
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
                    const valueCenter = valueLabel.mapToItem(rowMouse, valueLabel.width / 2, 0)
                    const direction = mouse.x <= valueCenter.x ? -1 : 1
                    const arrow = direction < 0 ? leftCue : cue
                    const arrowCenter = arrow.mapToItem(rowMouse, arrow.width / 2, 0).x
                    const move = rowItem.reorderable && Math.abs(mouse.x - arrowCenter) <= 14 * root.unit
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

    Text {
        anchors.left: parent.left
        anchors.leftMargin: 48 * root.unit
        anchors.right: sidebar.right
        anchors.rightMargin: 20 * root.unit
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 82 * root.unit
        text: root.status
        color: "#daffffff"
        font.family: root.theme.fontFamily
        font.pixelSize: 17 * root.unit
        elide: Text.ElideRight
        layer.enabled: text.length > 0
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
            Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }
}
