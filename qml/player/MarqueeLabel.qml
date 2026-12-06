import QtQuick

Item {
    id: root

    property string text: ""
    property string fontFamily: "SF Pro Display"
    property real pixelSize: 20
    property int weight: Font.Normal
    property color color: "#ffffff"
    property real gap: 24
    property bool animate: true

    clip: true
    implicitHeight: label.implicitHeight

    readonly property bool overflows: label.implicitWidth > width
    readonly property real overflowsBy: Math.max(0, label.implicitWidth - width + gap)

    Text {
        id: label
        x: 0
        anchors.verticalCenter: parent.verticalCenter
        text: root.text
        color: root.color
        font.family: root.fontFamily
        font.pixelSize: root.pixelSize
        font.weight: root.weight
        font.hintingPreference: Font.PreferNoHinting
        wrapMode: Text.NoWrap
        smooth: true
    }

    SequentialAnimation {
        id: marqueeMotion
        running: root.animate && root.overflows && root.visible
        loops: Animation.Infinite

        PauseAnimation { duration: 1800 }
        NumberAnimation {
            target: label
            property: "x"
            from: 0
            to: -root.overflowsBy
            duration: Math.max(1800, root.overflowsBy * 28)
            easing.type: Easing.InOutSine
        }
        PauseAnimation { duration: 1400 }
        NumberAnimation {
            target: label
            property: "x"
            from: -root.overflowsBy
            to: 0
            duration: 500
            easing.type: Easing.OutCubic
        }
    }

    function resetMarquee() {
        marqueeMotion.stop()
        label.x = 0
        if (animate && overflows && visible) marqueeMotion.restart()
    }
    onTextChanged: Qt.callLater(resetMarquee)
    onWidthChanged: Qt.callLater(resetMarquee)
    onAnimateChanged: Qt.callLater(resetMarquee)
    onVisibleChanged: Qt.callLater(resetMarquee)
    onOverflowsByChanged: Qt.callLater(resetMarquee)
}
