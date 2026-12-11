import QtQuick

// Single-line label that scrolls when its text doesn't fit.
// The text is drawn twice, `gap` apart. After `pauseMs` it slides left by one
// copy at a constant `speed` and snaps back seamlessly, then pauses again.
// `inset` is where the text rests and how far the edges fade while scrolling.
// Labels listed in `syncGroup` wait for each other and start every pass together.
Item {
    id: root

    property string text: ""
    property string fontFamily: "SF Pro Display"
    property real pixelSize: 20
    property int weight: Font.Normal
    property color color: "#ffffff"
    property real gap: 40
    property real speed: 60          // px per second
    property int pauseMs: 2000
    property real inset: 0
    property bool animate: true
    property var syncGroup: []

    clip: true
    implicitHeight: label.implicitHeight

    readonly property real textWidth: label.implicitWidth
    readonly property bool overflows: label.implicitWidth > Math.max(0, width - 2 * inset)
    readonly property real overflowsBy: overflows ? label.implicitWidth + gap : 0
    readonly property bool active: animate && overflows && visible && width > 0
    readonly property real fade: overflows ? Math.max(0, Math.min(width / 2, inset)) : 0

    property bool waiting: false
    property real offset: 0

    Item {
        id: strip
        anchors.fill: parent

        layer.enabled: root.fade > 0.5
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * root.texScale)),
            Math.max(1, Math.ceil(height * root.texScale)))
        layer.effect: ShaderEffect {
            readonly property real fadeL: root.fade / Math.max(1, root.width)
            readonly property real fadeR: root.fade / Math.max(1, root.width)
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/marquee_fade.frag.qsb"
        }

        Text {
            id: label
            x: root.inset + root.offset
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

        Text {
            visible: root.overflows
            x: label.x + label.implicitWidth + root.gap
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            color: root.color
            font: label.font
            wrapMode: Text.NoWrap
            smooth: true
        }
    }

    readonly property real texScale: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0)
        * (typeof appSettings !== "undefined" ? appSettings.uiScale : 1.0) * Math.max(1, scale)

    NumberAnimation {
        id: pass
        target: root
        property: "offset"
        from: 0
        to: -root.overflowsBy
        duration: Math.max(1, root.overflowsBy / Math.max(1, root.speed) * 1000)
        easing.type: Easing.Linear
        onFinished: {
            root.offset = 0
            if (root.active) pause.restart()
        }
    }

    Timer {
        id: pause
        interval: root.pauseMs
        onTriggered: {
            root.waiting = true
            root.tryStart()
        }
    }

    function members() {
        const list = [root]
        for (const m of (syncGroup || []))
            if (m && m !== root && list.indexOf(m) < 0) list.push(m)
        return list.filter(m => m.active)
    }

    // Start the pass once every scrolling label in the group has finished its pause.
    function tryStart() {
        const list = members()
        if (list.length === 0 || !list.every(m => m.waiting)) return
        for (const m of list) m.beginPass()
    }

    function beginPass() {
        waiting = false
        pause.stop()
        pass.restart()
    }

    function resetMarquee() {
        pass.stop()
        pause.stop()
        waiting = false
        offset = 0
        if (active) pause.restart()
        // A partner that stopped scrolling may be the one others were waiting on.
        for (const m of (syncGroup || [])) if (m && m !== root && m.waiting) m.tryStart()
    }

    onTextChanged: Qt.callLater(resetMarquee)
    onActiveChanged: Qt.callLater(resetMarquee)
    onGapChanged: Qt.callLater(resetMarquee)
}
