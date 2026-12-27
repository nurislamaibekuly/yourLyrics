import QtQuick
import YourLyrics 1.0

// The sync code: its letters crumble to ash, and the ash settles as a QR code. A tap takes it
// back to letters, and the other way.
Item {
    id: root

    required property var theme
    property string code: ""
    property string link: ""
    property color ink: "#ffffff"
    property real goal: 1
    property real progress: 1
    property real lettersIn: 1

    // With a new code: letters first, then everything else.
    function present() {
        change.stop()
        goal = 1
        progress = 0
        lettersIn = 0
        opening.restart()
    }
    function flip() {
        opening.stop()
        lettersIn = 1
        goal = goal > 0 ? 0 : 1
        change.to = goal
        change.restart()
    }
    onCodeChanged: if (code.length > 0 && !opening.running) { change.stop(); goal = 1; progress = 1 }

    SequentialAnimation {
        id: opening
        NumberAnimation {
            target: root; property: "lettersIn"; from: 0; to: 1; duration: root.theme.toggleDuration
            easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
        PauseAnimation { duration: 650 }
        NumberAnimation { target: root; property: "progress"; from: 0; to: 1; duration: 2600 }
    }
    NumberAnimation { id: change; target: root; property: "progress"; duration: 2000 }

    // Scanners need dark on light.
    SmoothRect {
        readonly property real shown: Math.max(0, Math.min(1, (root.progress - 0.42) / 0.36))
        readonly property real eased: shown * shown * (3 - 2 * shown)
        anchors.centerIn: parent
        width: ash.codeSize + 44
        height: width
        radius: 22
        color: "#ffffff"
        opacity: eased
        scale: 0.95 + 0.05 * eased
        visible: opacity > 0.001
    }

    Text {
        anchors.centerIn: parent
        visible: root.progress <= 0
        opacity: root.lettersIn
        scale: 0.95 + 0.05 * root.lettersIn
        text: root.code
        color: root.ink
        font.family: root.theme.fontFamily
        font.pixelSize: ash.fontSize
        font.weight: Font.DemiBold
        font.features: ({ "tnum": 1 })
        font.hintingPreference: Font.PreferNoHinting
    }

    AshCode {
        id: ash
        anchors.fill: parent
        text: root.code
        payload: root.link
        fontFamily: root.theme.fontFamily
        fontSize: 28
        codeSize: 188
        ink: root.ink
        progress: root.progress
    }

    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: root.flip()
    }
}
