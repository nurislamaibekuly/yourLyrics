pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window

// What was played, a week at a time, on a card to share. A page in Settings,
// and its own sheet over the TV's settings.
Item {
    id: root

    required property var sheet // the SheetView it is in
    property bool active: false
    property int back: 0
    readonly property var week: (playHistory.revision, favorites.revision, playHistory.week(back))
    readonly property string weekName: back === 0 ? "This week" : back === 1 ? "Last week" : back + " weeks ago"
    property string copyLabel: "Copy Image"
    property string saveLabel: "Save Image"
    property bool busy: false

    width: parent ? parent.width : 0
    implicitHeight: column.implicitHeight + 16

    onActiveChanged: {
        if (active) {
            back = 0
            grow.restart()
        }
        resetLabels()
    }
    onBackChanged: {
        resetLabels()
        card.pickedDay = -1
    }
    NumberAnimation { id: grow; target: card; property: "grown"; from: 0; to: 1; duration: 700; easing.type: Easing.OutCubic }

    function resetLabels() {
        labelTimer.stop()
        busy = false
        copyLabel = "Copy Image"
        saveLabel = "Save Image"
    }
    Timer { id: labelTimer; interval: 1800; onTriggered: root.resetLabels() }

    function step(by) {
        if (by > 0 ? week.earlier : back > 0)
            back += by
    }

    function share(card, copy) {
        if (busy || !card || card.empty)
            return
        const name = week.file
        // 1080 pixels wide on any screen: Qt multiplies the size by the screen's own scale.
        const wide = 1080 / Math.max(1, Screen.devicePixelRatio)
        busy = card.grabToImage(function (result) {
            if (copy)
                shareLyricsExporter.copyCard(result.image, name)
            else
                shareLyricsExporter.saveCard(result.image, name)
        }, Qt.size(Math.round(wide), Math.round(wide * card.height / card.width)))
    }

    Connections {
        target: shareLyricsExporter
        enabled: root.active
        function onCopyFinished(ok) {
            root.busy = false
            root.copyLabel = ok ? "Copied" : "Couldn't Copy"
            labelTimer.restart()
        }
        function onSaveFinished(ok, cancelled, message) {
            root.busy = false
            if (cancelled)
                return
            root.saveLabel = ok ? "Saved" : "Couldn't Save"
            labelTimer.restart()
        }
    }

    // Left is the week before.
    function navigate(key, activate, repeat) {
        if (key === Qt.Key_Left)
            root.step(1)
        else if (key === Qt.Key_Right)
            root.step(-1)
    }

    component RoundButton: SmoothRect {
        id: button
        property bool pointsRight: false
        property bool available: true
        signal clicked()
        width: 34
        height: 34
        radius: 17
        antialiasing: true
        color: buttonMouse.containsMouse && available ? root.sheet.closeHoverColor : root.sheet.closeBgColor
        opacity: available ? 1 : 0.4
        Accessible.role: Accessible.Button
        Accessible.name: pointsRight ? "Next week" : "Previous week"
        Accessible.onPressAction: if (available) clicked()
        Image {
            anchors.centerIn: parent
            anchors.horizontalCenterOffset: button.pointsRight ? 1 : -1
            width: 15
            height: 15
            rotation: button.pointsRight ? 180 : 0
            source: "qrc:/shared/icons/sf-chevron-left.svg"
            sourceSize: Qt.size(60, 60)
            fillMode: Image.PreserveAspectFit
            layer.enabled: !root.sheet.isDark
            layer.effect: MultiEffect { colorization: 1; colorizationColor: root.sheet.inkColor }
        }
        MouseArea {
            id: buttonMouse
            anchors.fill: parent
            hoverEnabled: true
            enabled: button.available
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    component WideButton: SmoothRect {
        id: wide
        property string text: ""
        signal clicked()
        height: 46
        radius: 23
        antialiasing: true
        color: wideMouse.pressed ? root.sheet.closeHoverColor : root.sheet.groupBgColor
        Text {
            anchors.centerIn: parent
            text: wide.text
            color: root.sheet.inkColor
            font.family: root.sheet.theme.fontFamily
            font.pixelSize: 16
            font.weight: Font.DemiBold
        }
        MouseArea {
            id: wideMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: wide.clicked()
        }
    }

    Column {
        id: column
        x: 18
        width: parent.width - 36
        spacing: 14

        Item {
            width: parent.width
            height: 34
            RoundButton {
                available: Boolean(root.week.earlier)
                onClicked: root.step(1)
            }
            Text {
                anchors.centerIn: parent
                text: root.weekName
                color: root.sheet.inkColor
                font.family: root.sheet.theme.fontFamily
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            RoundButton {
                anchors.right: parent.right
                pointsRight: true
                available: root.back > 0
                onClicked: root.step(-1)
            }
        }

        // Rounded here only: the picture that is shared has square corners.
        Item {
            id: frame
            width: parent.width
            height: card.height * card.scale
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
                                       Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                property vector2d size: Qt.vector2d(Math.max(1, frame.width), Math.max(1, frame.height))
                property real radius: 26
                property real bleedProgress: 0
                property real fadeX: 0
                property real fadeStart: 0
            }
            RecapCard {
                id: card
                width: implicitWidth
                height: implicitHeight
                scale: parent.width / width
                transformOrigin: Item.TopLeft
                theme: root.sheet.theme
                week: root.week
                current: root.back === 0
            }
        }

        FadedText {
            width: parent.width
            visible: card.empty || !playHistory.enabled
            text: !playHistory.enabled ? "Listening history is off, so new songs aren't added."
                : "Play some songs and they show up here. A song counts after 30 seconds."
            color: Qt.alpha(root.sheet.inkColor, 0.6)
            font.family: root.sheet.theme.fontFamily
            font.pixelSize: 14
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
        WideButton {
            width: parent.width
            visible: !playHistory.enabled
            text: "Turn On Listening History"
            onClicked: playHistory.enabled = true
        }
        Row {
            visible: !card.empty
            spacing: 10
            opacity: root.busy ? 0.5 : 1
            WideButton { width: (column.width - 10) / 2; text: root.copyLabel; onClicked: root.share(card, true) }
            WideButton { width: (column.width - 10) / 2; text: root.saveLabel; onClicked: root.share(card, false) }
        }
    }
}
