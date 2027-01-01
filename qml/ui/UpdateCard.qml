pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window

// Reusable Software Update card used in both UpdateSheet and SettingsSheet (About).
SmoothRect {
    id: card

    required property var theme
    required property bool isDark
    required property color inkColor
    required property color accentColor
    required property color cardColor
    property string version: updateChecker.version || ""
    property string sizeText: updateChecker.sizeText || ""
    property string notes: updateChecker.notes || ""
    property bool showLater: false

    signal updateClicked()
    signal laterClicked()
    signal learnMoreClicked()

    readonly property real screenDpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * appSettings.uiScale

    function cleanInline(text) {
        return String(text || "")
            .replace(/<!--[\s\S]*?-->/g, "")
            .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
            .replace(/[*_`~]{1,3}([^*_`~]+)[*_`~]{1,3}/g, "$1")
            .replace(/<[^>]+>/g, "")
            .replace(/\s+/g, " ")
            .trim()
    }

    function parseNoteBlocks(rawNotes) {
        const blocks = []
        let open = null
        let afterBlank = true
        const lines = String(rawNotes || "").replace(/\r\n?/g, "\n").split("\n")
        function push(kind, text) {
            open = { kind: kind, text: text }
            blocks.push(open)
            afterBlank = false
        }
        for (let i = 0; i < lines.length; ++i) {
            const line = lines[i].trim()
            if (!line) {
                open = null
                afterBlank = true
                continue
            }
            const heading = line.match(/^#{1,6}\s+(.*)$/)
            if (heading) {
                push("heading", cleanInline(heading[1]))
                continue
            }
            const bullet = line.match(/^[-*+]\s+(.*)$/)
            if (bullet) {
                push("bullet", cleanInline(bullet[1]))
                continue
            }
            if (/^(-{3,}|\*{3,}|={3,})$/.test(line) || /^!\[/.test(line))
                continue
            const text = cleanInline(line.replace(/^>\s?/, ""))
            if (open && !afterBlank && open.kind !== "heading")
                open.text = (open.text + " " + text).trim()
            else
                push("text", text)
        }
        const filtered = blocks.filter(function (b) { return b.text.length > 0 })
        if (filtered.length === 0) {
            filtered.push({
                kind: "text",
                text: "This update includes new features, improvements and bug fixes."
            })
        }
        return filtered
    }

    readonly property var noteBlocks: parseNoteBlocks(notes)

    implicitHeight: cardCol.implicitHeight + 40
    radius: 26
    color: cardColor
    antialiasing: true

    Column {
        id: cardCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 20
        spacing: 0

        // Header: 58x58 rounded app icon + version title + size subtitle
        Row {
            width: parent.width
            spacing: 14

            Item {
                width: 58
                height: 58
                anchors.verticalCenter: parent.verticalCenter

                SmoothRect {
                    id: iconMask
                    anchors.fill: parent
                    radius: 14
                    color: "white"
                    antialiasing: true
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * card.screenDpr)),
                        Math.max(1, Math.ceil(height * card.screenDpr)))
                }

                Image {
                    anchors.fill: parent
                    source: "qrc:/shared/update-icon.png"
                    sourceSize: Qt.size(Math.round(58 * card.screenDpr), Math.round(58 * card.screenDpr))
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    mipmap: true
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * card.screenDpr)),
                        Math.max(1, Math.ceil(height * card.screenDpr)))
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: iconMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                }

                SmoothRect {
                    anchors.fill: parent
                    radius: 14
                    color: "transparent"
                    border.width: 0.5
                    border.color: card.isDark ? "#24ffffff" : "#1f000000"
                    antialiasing: true
                }
            }

            Column {
                width: parent.width - 72
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                Text {
                    width: parent.width
                    text: "yourLyrics " + card.version
                    color: card.inkColor
                    font.family: card.theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.34
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: card.sizeText.length > 0
                        ? card.sizeText
                        : ("Version " + card.version)
                    color: card.isDark ? "#a6ebebf5" : "#a63c3c43"
                    font.family: card.theme.fontFamily
                    font.pixelSize: 14
                    font.weight: Font.Normal
                    elide: Text.ElideRight
                }

                Text {
                    visible: updateChecker.installState === "failed" && text.length > 0
                    width: parent.width
                    text: updateChecker.installError
                    color: card.isDark ? "#ff6961" : "#d70015"
                    font.family: card.theme.fontFamily
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
            }
        }

        Text {
            visible: text.length > 0
            width: parent.width
            topPadding: 12
            text: updateChecker.installHint
            color: card.isDark ? "#a6ebebf5" : "#a63c3c43"
            font.family: card.theme.fontFamily
            font.pixelSize: 14
            lineHeight: 1.2
            wrapMode: Text.Wrap
        }

        // Release notes blocks
        Column {
            width: parent.width
            topPadding: 16
            spacing: 10

            Repeater {
                model: card.noteBlocks

                delegate: Text {
                    required property var modelData
                    width: parent ? parent.width : 0
                    text: modelData.kind === "bullet" ? ("•  " + modelData.text) : modelData.text
                    color: card.inkColor
                    font.family: card.theme.fontFamily
                    font.pixelSize: 15
                    font.weight: modelData.kind === "heading" ? Font.DemiBold : Font.Normal
                    lineHeight: 1.4
                    wrapMode: Text.Wrap
                }
            }
        }

        // Top-bordered action stack
        Item {
            width: parent.width
            height: 18
        }

        Rectangle {
            width: parent.width
            height: 0.5
            color: card.isDark ? "#7a545458" : "#243c3c43"
        }

        Column {
            width: parent.width
            topPadding: 18
            spacing: 6

            Rectangle {
                width: parent.width
                height: 48
                radius: 24
                opacity: updateChecker.installBusy ? 0.75 : 1.0
                clip: true
                color: updateNowMouse.pressed
                    ? Qt.darker(card.accentColor, 1.09)
                    : (updateNowMouse.containsMouse ? Qt.lighter(card.accentColor, 1.06) : card.accentColor)
                antialiasing: true
                Behavior on color { ColorAnimation { duration: 120 } }

                // Download progress fills the button from the left
                Rectangle {
                    visible: updateChecker.installState === "downloading"
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * updateChecker.installProgress
                    color: "#33ffffff"
                    Behavior on width { NumberAnimation { duration: 150 } }
                }

                Text {
                    anchors.centerIn: parent
                    text: updateChecker.actionText
                    color: "#ffffff"
                    font.family: card.theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.25
                }

                MouseArea {
                    id: updateNowMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: !updateChecker.installBusy
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.updateClicked()
                }
            }

            Rectangle {
                visible: card.showLater
                width: parent.width
                height: 42
                radius: 21
                color: laterMouse.pressed
                    ? "#2e787880"
                    : (laterMouse.containsMouse ? "#1a787880" : "transparent")
                opacity: laterMouse.pressed ? 0.85 : 1.0
                antialiasing: true
                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    text: "Remind Me Later"
                    color: card.accentColor
                    font.family: card.theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.Medium
                    font.letterSpacing: -0.16
                }

                MouseArea {
                    id: laterMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.laterClicked()
                }
            }

            Rectangle {
                width: parent.width
                height: 42
                radius: 21
                color: learnMouse.pressed
                    ? "#2e787880"
                    : (learnMouse.containsMouse ? "#1a787880" : "transparent")
                opacity: learnMouse.pressed ? 0.85 : 1.0
                antialiasing: true
                Behavior on color { ColorAnimation { duration: 120 } }

                Text {
                    anchors.centerIn: parent
                    text: "Learn More"
                    color: card.accentColor
                    font.family: card.theme.fontFamily
                    font.pixelSize: 16
                    font.weight: Font.Medium
                    font.letterSpacing: -0.16
                }

                MouseArea {
                    id: learnMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: card.learnMoreClicked()
                }
            }
        }
    }
}
