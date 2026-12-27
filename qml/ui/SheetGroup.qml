import QtQuick

// A titled card of rows inside a SheetView, with an optional note under it.
Item {
    id: root

    required property var sheet
    property string title: ""
    property string note: ""
    default property alias rows: column.data
    // The rows as items, for remote control and search.
    readonly property alias rowItems: column.children
    readonly property alias card: cardRect

    width: parent ? parent.width : 0
    implicitHeight: cardRect.y + cardRect.height + (noteText.visible ? noteText.implicitHeight : 0)

    FadedText {
        id: titleText
        visible: root.title.length > 0
        x: 36
        width: parent.width - 72
        text: root.title
        color: Qt.alpha(root.sheet.inkColor, 0.6)
        font.family: root.sheet.theme.fontFamily
        font.pixelSize: 13
        font.weight: Font.Medium
        elide: Text.ElideRight
    }

    SmoothRect {
        id: cardRect
        x: 18
        y: titleText.visible ? titleText.implicitHeight + 8 : 0
        width: parent.width - 36
        height: column.implicitHeight
        radius: 26
        color: root.sheet.groupBgColor
        antialiasing: true

        Column {
            id: column
            width: parent.width
        }
    }

    FadedText {
        id: noteText
        visible: root.note.length > 0
        anchors.top: cardRect.bottom
        x: 36
        width: parent.width - 72
        topPadding: 8
        text: root.note
        color: Qt.alpha(root.sheet.inkColor, 0.6)
        font.family: root.sheet.theme.fontFamily
        font.pixelSize: 13
        lineHeight: 1.16
        wrapMode: Text.WordWrap
    }
}
