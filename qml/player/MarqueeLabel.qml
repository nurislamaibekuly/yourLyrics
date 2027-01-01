import QtQuick

// Single-line label that scrolls when its text doesn't fit, the way Apple Music does it.
// The text is drawn twice, `gap` apart. One round is the pause and the slide to the second copy
// together, run through a single ease in and out: the text gathers speed and slows down again.
// Labels listed in `syncGroup` start every round together. Each slides at the same speed, so
// the shorter one arrives first and waits for the other.
// `inset` is where the text rests and how far the edges fade while it doesn't fit.
Item {
    id: root

    property string text: ""
    property string fontFamily: "SF Pro Display"
    property real pixelSize: 20
    property int weight: Font.Normal
    property color color: "#ffffff"
    property real gap: 32
    property real speed: 30          // px per second, before the easing
    property int pauseMs: 3000
    property real inset: 0
    // In the middle while the text fits.
    property bool centered: false
    property bool animate: true
    property var syncGroup: []
    // Explicit badge after the text, scrolling with it; 0 hides it.
    property real badgeSize: 0
    property real badgeGap: 6

    clip: true
    implicitHeight: label.implicitHeight

    readonly property real textWidth: label.implicitWidth + (badgeSize > 0 ? badgeGap + badgeSize : 0)
    readonly property bool overflows: textWidth > Math.max(0, width - (centered ? 2 : 1) * inset)
    readonly property real overflowsBy: overflows ? textWidth + gap : 0
    readonly property real slideMs: overflowsBy / Math.max(1, speed) * 1000
    readonly property bool active: animate && overflows && visible && width > 0
    readonly property real fade: overflows ? Math.max(0, Math.min(width / 2, inset)) : 0

    // Names what the text belongs to (the song). When it changes, the old text lifts away
    // and the new one rises in; other changes to the text show at once.
    property string changeKey: ""
    property int changeDelay: 0
    // Apple Music's player on a phone swaps the text without any animation.
    property bool changeAtOnce: false
    property string shownText: ""
    property string shownKey: ""
    property real changeFade: 1
    property real changeShift: 0

    function applyText() {
        if (changeAtOnce) {
            changeAnim.stop()
            changeFade = 1
            changeShift = 0
            shownKey = changeKey
            shownText = text
            return
        }
        if (changeAnim.running && !changeAnim.swapped)
            return // still leaving; the latest text comes in after
        if (changeKey === shownKey || shownText === text || !visible) {
            shownKey = changeKey
            shownText = text
            return
        }
        changeAnim.swapped = false
        changeAnim.restart()
    }
    onChangeKeyChanged: Qt.callLater(applyText)
    Component.onCompleted: {
        shownKey = changeKey
        shownText = text
    }

    SequentialAnimation {
        id: changeAnim
        property bool swapped: false
        ParallelAnimation {
            NumberAnimation { target: root; property: "changeFade"; to: 0; duration: 190; easing.type: Easing.InSine }
            NumberAnimation { target: root; property: "changeShift"; to: -root.height * 0.32; duration: 190; easing.type: Easing.InSine }
        }
        ScriptAction {
            script: {
                changeAnim.swapped = true
                root.shownKey = root.changeKey
                root.shownText = root.text
                root.changeShift = root.height * 0.42
            }
        }
        PauseAnimation { duration: root.changeDelay }
        ParallelAnimation {
            NumberAnimation { target: root; property: "changeFade"; to: 1; duration: 420; easing.type: Easing.OutCubic }
            NumberAnimation { target: root; property: "changeShift"; to: 0; duration: 520; easing.type: Easing.OutCubic }
        }
    }

    property real roundMs: 1
    property real round: 0 // 0 to 1, eased
    readonly property real offset: !active ? 0
        : -overflowsBy * Math.max(0, Math.min(1, (round * roundMs - pauseMs) / Math.max(1, slideMs)))

    Item {
        id: strip
        anchors.fill: parent
        opacity: root.changeFade
        transform: Translate { y: root.changeShift }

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
            x: root.centered && !root.overflows ? (root.width - root.textWidth) / 2 : root.inset + root.offset
            anchors.verticalCenter: parent.verticalCenter
            text: root.shownText
            color: root.color
            font.family: root.fontFamily
            font.pixelSize: root.pixelSize
            font.weight: root.weight
            font.hintingPreference: Font.PreferNoHinting
            wrapMode: Text.NoWrap
            smooth: true
        }

        // SF Symbols "e.square.fill", centred on the capitals (0.7 em).
        component Badge: Image {
            visible: root.badgeSize > 0
            width: root.badgeSize
            height: root.badgeSize
            y: label.y + label.baselineOffset - root.pixelSize * 0.35 - height / 2
            source: root.badgeSize > 0 ? "qrc:/icons/sf-explicit.png" : ""
            opacity: 0.45
            smooth: true
            mipmap: true
        }

        Badge {
            x: label.x + label.implicitWidth + root.badgeGap
        }

        Badge {
            visible: root.overflows && root.badgeSize > 0
            x: label.x + root.textWidth + root.gap + label.implicitWidth + root.badgeGap
        }

        Text {
            visible: root.overflows
            x: label.x + root.textWidth + root.gap
            anchors.verticalCenter: parent.verticalCenter
            text: root.shownText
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
        property: "round"
        from: 0
        to: 1
        loops: Animation.Infinite
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1]
    }

    function members() {
        const list = [root]
        for (const m of (syncGroup || []))
            if (m && m !== root && list.indexOf(m) < 0) list.push(m)
        return list
    }

    // Everyone in the group starts over together.
    function restart() {
        const list = members()
        const longest = Math.max(1, ...list.filter(m => m.active).map(m => m.pauseMs + m.slideMs))
        for (const m of list) m.run(longest)
    }
    function run(ms) {
        pass.stop()
        round = 0
        roundMs = ms
        pass.duration = ms
        if (active) pass.start()
    }

    onTextChanged: Qt.callLater(applyText)
    onShownTextChanged: Qt.callLater(restart)
    onActiveChanged: Qt.callLater(restart)
    onSlideMsChanged: Qt.callLater(restart)
}
