import QtQuick
import QtQuick.Effects
import "../solarium"
import "../solarium/SolariumSprings.js" as Springs

// Sing mode button and vocal slider, moving and sized the way Apple Music's does on iOS.
// It grows up and left from the bottom-right corner:
//   off   38 pt round button with the microphone and sparkles
//   on    38 by 78 capsule filled to the level of the part being turned down
//   held  the whole capsule twice as large; letting go at the top (the full song)
//         switches Sing mode off
Item {
    id: root

    property Item backdropSource: null
    property bool liquidGlass: true
    property bool active: false
    property real level: 0.2
    // The slider sets the music instead of the vocals.
    property bool vocalsOnly: false
    // 0 to 1 while the voice model is downloading, otherwise negative.
    property real download: -1
    // Off until there is nothing left to download.
    property bool ready: true
    property bool focused: false
    // The remote is changing the level: opens up like a drag does.
    property bool adjusting: false
    readonly property bool enlarged: dragging || adjusting
    property real focusProgress: focused ? 1.0 : 0.0
    Behavior on focusProgress { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    // Side of the round button; every other size follows it.
    property real buttonSize: 38
    // The bottom-right corner, in the parent.
    property real anchorRight: 0
    property real anchorBottom: 0

    signal toggled(bool on)
    signal levelEdited(real level)
    signal levelReset()

    readonly property real unit: buttonSize / 38
    readonly property real clampedLevel: Springs.clamp(level, 0, 1)
    property bool dragging: false

    // 0 off, 1 on, 2 held.
    readonly property int mode: !active ? 0 : enlarged ? 2 : 1
    property int lastMode: 0

    // Each of these moves on its own spring or curve.
    property real bodyHeight: 38   // 38 off, 78 on
    property real grow: 1          // 2 while held
    property real full: 1          // 1 fills the capsule whatever the level is
    property real solid: 0         // how far the white is there
    property real lifted: 0        // the shadow under a held capsule
    property real overshoot: 0     // points dragged past an end, up is positive
    property real tall: 1          // the stretch that gives
    property real slim: 1
    property var springs: ({})

    readonly property real shownLevel: clampedLevel + (1 - clampedLevel) * full
    // At its lowest the level still shows.
    readonly property real lowest: 10 / 78
    readonly property real restAlpha: liquidGlass ? 1.0 : 0.5

    width: 38 * grow * slim * unit
    height: bodyHeight * grow * tall * unit
    x: anchorRight - width / 2 - 19 * grow * unit
    // Stretched, it gets longer both ways and leans after the finger.
    y: anchorBottom - height / 2 - bodyHeight * grow * unit / 2 - overshoot * 0.01 * grow * unit

    // At the top the song is as it is, so Sing mode has nothing to do.
    function settleLevel() {
        if (clampedLevel < 0.995) return
        toggled(false)
        levelReset()
    }

    function springValue(name, to, stiffness, damping) {
        springs[name] = Springs.springTo(springs[name], root[name], to, stiffness, damping)
        moving.running = true
    }
    function place(name, value) {
        delete springs[name]
        root[name] = value
    }

    onModeChanged: {
        const from = lastMode
        lastMode = mode
        dropping.stop()
        closing.stop()
        emptying.stop()
        emptyingAlong.stop()
        if (mode === 2) {
            springValue("bodyHeight", 78, 288, 26.5)
            springValue("grow", 2, 288, 26.5)
            springValue("solid", 1, 300, 40)
            springValue("lifted", 1, 300, 40)
            if (from === 0) place("full", 0)
            else springValue("full", 0, 300, 40)
        } else if (mode === 1) {
            springValue("solid", restAlpha, 300, 40)
            springValue("lifted", 0, 300, 40)
            if (from === 2) {
                springValue("grow", 1, 250, 20)
                springValue("full", 0, 300, 40)
            } else {
                // Opens full, then comes down to the level.
                springValue("bodyHeight", 78, 194, 24)
                springValue("grow", 1, 194, 24)
                place("full", 1)
                dropping.start()
            }
            release()
        } else {
            delete springs.bodyHeight
            delete springs.grow
            if (from === 2) delete springs.solid
            springValue("lifted", 0, 300, 40)
            if (from === 2) {
                place("full", 1)
                release()
            } else {
                springValue("full", 1, 158, 25)
            }
            closing.wait = from === 2 ? 0 : 100
            closing.start()
            // Let go at the top, the white goes as it shrinks; switched off, after that.
            if (from === 2) emptyingAlong.start()
            else emptying.start()
        }
        if (mode === 0) {
            iconOff.interval = from === 2 ? 600 : 700
            iconOff.restart()
        } else {
            iconOff.stop()
            if (from === 0) startIcon()
        }
    }
    function release() {
        overshoot = 0
        springValue("tall", 1, 250, 20)
        springValue("slim", 1, 250, 20)
    }
    function stretch(points) {
        overshoot = points
        place("tall", 1 + Math.abs(points) / 12 / 78)
        place("slim", 1 - Math.min(0.3, Math.abs(points) / 75 / 38))
    }

    Component.onCompleted: {
        if (active) {
            springs = {}
            dropping.stop()
            bodyHeight = 78
            full = 0
            solid = restAlpha
            lastMode = mode
            startIcon()
            iconTime = 1
        }
    }

    FrameAnimation {
        id: moving
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            let busy = false
            for (const name in root.springs) {
                const spring = root.springs[name]
                Springs.stepAnalyticalSpring(spring, dt)
                if (Springs.isAnalyticalSettled(spring, 0.0005, 0.005)) {
                    root[name] = spring.target
                    delete root.springs[name]
                } else {
                    root[name] = spring.value
                    busy = true
                }
            }
            running = busy
        }
    }
    SequentialAnimation {
        id: dropping
        PauseAnimation { duration: 300 }
        NumberAnimation {
            target: root; property: "full"; to: 0; duration: 850
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.35, 0, 0.25, 1, 1, 1]
        }
    }
    SequentialAnimation {
        id: closing
        property int wait: 100
        PauseAnimation { duration: closing.wait }
        ParallelAnimation {
            NumberAnimation {
                target: root; property: "bodyHeight"; to: 38; duration: 750
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [1, 0, 0.35, 1, 1, 1]
            }
            NumberAnimation {
                target: root; property: "grow"; to: 1; duration: 750
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [1, 0, 0.35, 1, 1, 1]
            }
        }
    }
    SequentialAnimation {
        id: emptying
        PauseAnimation { duration: 700 }
        ScriptAction { script: delete root.springs.solid }
        NumberAnimation { target: root; property: "solid"; to: 0; duration: 250; easing.type: Easing.InOutQuad }
    }
    NumberAnimation {
        id: emptyingAlong
        target: root; property: "solid"; to: 0; duration: 750
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [1, 0, 0.35, 1, 1, 1]
    }

    transform: [
        Scale {
            origin.x: root.width * 0.5
            origin.y: root.height * 0.5
            xScale: root.liquidGlass ? platter.glass.hostScaleX : 1.0
            yScale: root.liquidGlass ? platter.glass.hostScaleY : 1.0
        },
        Translate {
            x: root.liquidGlass ? platter.glass.hostTx : 0.0
            y: root.liquidGlass ? platter.glass.hostTy : 0.0
        }
    ]

    SoftShadow {
        anchors.fill: parent
        offsetY: 5 * root.unit
        radius: Math.min(width, height) / 2
        blur: 18 * root.unit
        color: "#4d000000"
        opacity: root.lifted
        visible: opacity > 0.001
    }

    GlassPillSurface {
        id: platter
        anchors.fill: parent
        backdropSource: root.backdropSource
        liquidGlass: root.liquidGlass
        dark: true
        pressScaleAmount: 0.03
        pressTranslateAmount: 3.0
    }

    // A microphone, or a note when the slider sets the music. Off, it is always the
    // microphone. Switched on, it pops and the sparkles fly off and come back; after a second
    // they keep drifting away and returning while the whole symbol breathes.
    // Everything is in points of a 28 pt symbol whose middle is 0, 0.
    readonly property real iconUnit: 38 / 36 * 32 / 28 * grow * unit
    property real noted: active && vocalsOnly ? 1 : 0
    Behavior on noted { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }

    property real iconTime: 0    // seconds since it was switched on
    property real iconRest: 1    // 1 when the symbol lies still
    property real iconRestTime: 0
    property bool iconLeaving: true
    readonly property real iconLoop: iconTime - 1

    function startIcon() {
        iconTime = 0
        iconRest = 0
        iconRestTime = 0
        iconLeaving = false
    }
    Timer {
        id: iconOff
        onTriggered: {
            root.iconRestTime = 0
            root.iconLeaving = true
        }
    }
    FrameAnimation {
        running: root.visible && (!root.iconLeaving || root.iconRest < 1)
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            if (!root.iconLeaving) {
                root.iconTime += dt
                return
            }
            root.iconRestTime += dt
            root.iconRest = root.iconRestTime > 0.8 ? 1 : Springs.springResponse(root.iconRestTime, 168.344, 25.95)
        }
    }

    readonly property real micScale: {
        const pop = iconLoop >= 0 ? 1
            : (1 + 0.2 * Springs.springResponse(iconTime, 150, 25))
              * (1 - 0.16667 * Springs.springResponse(iconTime - 0.25, 150, 25))
        return pop + (1 - pop) * iconRest
    }
    readonly property real breath: {
        if (iconLoop < 0) return 1
        const wave = 0.5 - 0.5 * Math.cos(2 * Math.PI * (iconLoop % 3) / 3)
        return 1 + 0.15 * wave * (1 - iconRest)
    }

    component Sparkle: Image {
        id: sparkle
        property real points: 4
        property real homeX: 0
        property real homeY: 0
        // Where it drifts off to and comes back from, and how much it turns and grows there.
        property real outX: 0
        property real outY: 0
        property real backX: 0
        property real backY: 0
        property real outTurn: 0
        property real backTurn: 0
        property real outScale: 1.5
        property real backScale: 0.5
        // When it leaves and returns after switching on, and when its drifting starts.
        property real leaves: 0
        property real returns: 0.5
        property real drifts: 0
        property real flip: 1

        readonly property var pose: {
            let dx = 0, dy = 0, size = 1, turn = 0, seen = 1
            const t = root.iconTime
            if (root.iconLoop < 0) {
                if (t < returns) {
                    const gone = Springs.springResponse(t - leaves, 150, 25)
                    size = 1 + gone
                    turn = -10 * flip * gone
                    seen = 1 - gone
                } else {
                    const back = Springs.springResponse(t - returns, 111 / 1.4, 11 / 1.4)
                    size = 0.2 + 0.8 * back
                    turn = 10 * flip * (1 - back)
                    seen = Springs.springResponse(t - returns, 150, 25)
                }
            } else if (root.iconLoop > drifts) {
                const p = ((root.iconLoop - drifts) % 2) / 2
                const away = p < 0.5
                const k = away ? p / 0.5 : 1 - Springs.clamp((p - 0.51) / 0.49, 0, 1)
                dx = k * (away ? outX : backX)
                dy = k * (away ? outY : backY)
                size = 1 + k * ((away ? outScale : backScale) - 1)
                turn = k * (away ? outTurn : backTurn)
                seen = 1 - k
            }
            const r = 1 - root.iconRest
            return { x: dx * r, y: dy * r, size: 1 + (size - 1) * r, turn: turn * r, seen: 1 + (seen - 1) * r }
        }
        // The symbol fills 130 of the picture's 192 pixels.
        width: points * root.iconUnit * 192 / 130
        height: width
        x: (parent.width - width) / 2 + (homeX + pose.x) * root.breath * root.iconUnit
        y: (parent.height - height) / 2 + (homeY + pose.y) * root.breath * root.iconUnit
        source: "qrc:/icons/sf-sparkle.png"
        smooth: true
        mipmap: true
        scale: pose.size * root.breath
        rotation: pose.turn
        opacity: pose.seen
    }
    component Symbol: Image {
        width: 15.46 * root.iconUnit * 192 / 131
        height: width
        x: (parent.width - width) / 2 - 0.555 * root.breath * root.iconUnit
        y: (parent.height - height) / 2
        smooth: true
        mipmap: true
        visible: opacity > 0.001
    }
    component Microphone: Item {
        id: mic
        property color tint: "#ffffff"
        width: 44 * root.iconUnit
        height: width
        x: (root.width - width) / 2
        // In the middle of the round button, which is the bottom end of the capsule.
        readonly property real restY: root.height - 19 * root.grow * root.tall * root.unit - height / 2

        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale),
                                   Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale))
        layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: mic.tint
        }

        Symbol {
            source: "qrc:/icons/sf-music-mic.png"
            opacity: 1.0 - root.noted
            scale: (1.0 - 0.4 * root.noted) * root.micScale * root.breath
        }
        Symbol {
            source: "qrc:/icons/sf-music-note.png"
            opacity: root.noted
            scale: (0.6 + 0.4 * root.noted) * root.micScale * root.breath
        }
        Sparkle {
            points: 4.86; homeX: -5.315; homeY: -4.064
            outX: -1; outY: -1.5; backX: 1; backY: 1.5; outTurn: 10; backTurn: -10
            leaves: 0.09; returns: 0.585; drifts: 0.355
        }
        Sparkle {
            points: 3.78; homeX: -0.401; homeY: 7.108
            outY: 1; backY: -1; outTurn: -5; backTurn: 10
            leaves: 0; returns: 0.49; drifts: 0
        }
        Sparkle {
            points: 5.98; homeX: 5.112; homeY: 3.64
            outX: 1.588; outY: 1; backX: -1; backY: -1; outTurn: -10; backTurn: 10
            outScale: 1.4; backScale: 0.6
            leaves: 0.195; returns: 0.745; drifts: 0.83; flip: -1
        }
    }

    // Apple TV focus fill.
    Rectangle {
        anchors.fill: parent
        radius: Math.min(width, height) / 2
        color: "#f2f2f5"
        opacity: root.focusProgress * (root.active ? 0.35 : 1.0)
        visible: opacity > 0.001
        antialiasing: true
    }

    // White on the glass. The fill covers it and has a dark one of its own.
    Microphone {
        y: restY
        opacity: 0.95
        tint: root.active ? "#ffffff" : Qt.tint("#ffffff", Qt.rgba(0.07, 0.07, 0.08, root.focusProgress))
    }

    // The vocal level: the bottom part of a full capsule, so its ends stay round.
    Item {
        id: fill
        width: root.width
        readonly property bool loading: root.download >= 0 && !root.active
        height: root.height * (loading ? root.download : root.lowest + (1 - root.lowest) * root.shownLevel)
        y: root.height - height
        visible: loading || root.solid > 0.001
        clip: true

        Rectangle {
            y: -fill.y
            width: root.width
            height: root.height
            radius: Math.min(width, height) / 2
            color: "#ffffff"
            opacity: fill.loading ? root.restAlpha : root.solid
            antialiasing: true
        }
        // Whole even where the white is see-through, or it could not be made out.
        Microphone {
            y: restY - fill.y
            tint: root.liquidGlass ? "#666666" : "#404040"
            opacity: fill.loading ? 1 : Math.min(1, root.solid / root.restAlpha)
        }
    }

    MouseArea {
        id: touch
        anchors.fill: parent
        // Easier to hit than it looks, except below, where other buttons can be.
        anchors.margins: -14
        anchors.bottomMargin: -4
        preventStealing: true
        cursorShape: Qt.ArrowCursor
        property real startX: 0
        property real startY: 0
        property real startLevel: 0
        property real lastX: 0
        property real lastY: 0

        function glassPoint(ev) { return mapToItem(platter.glass, ev.x, ev.y) }

        // Held for a moment, or moved: it grows and follows the finger.
        function hold() {
            holdTimer.stop()
            // There is a question to answer first; a click asks it.
            if (!root.active && !root.ready) return false
            startX = lastX
            startY = lastY
            startLevel = root.active ? root.clampedLevel : 1
            root.dragging = true
            if (!root.active) {
                // The song as it is, to be turned down from there.
                root.toggled(true)
                root.levelEdited(1)
            }
            return true
        }
        Timer {
            id: holdTimer
            interval: 250
            onTriggered: touch.hold()
        }

        onPressed: function (ev) {
            const p = mapToItem(root.parent, ev.x, ev.y)
            startX = lastX = p.x
            startY = lastY = p.y
            holdTimer.restart()
            if (root.liquidGlass)
                platter.glass.beginPress(p.x, p.y, glassPoint(ev).x, glassPoint(ev).y)
        }
        onPositionChanged: function (ev) {
            if (!pressed) return
            const p = mapToItem(root.parent, ev.x, ev.y)
            lastX = p.x
            lastY = p.y
            if (root.liquidGlass)
                platter.glass.updatePress(p.x, p.y, glassPoint(ev).x, glassPoint(ev).y)
            if (!root.dragging) {
                if (Math.hypot(p.x - startX, p.y - startY) > 10) hold()
                return
            }
            // The level's own travel, in the points of a capsule that is not grown.
            const travel = 78 * (1 - root.lowest)
            const wanted = startLevel - (p.y - startY) / (2 * travel * root.unit)
            root.levelEdited(Springs.clamp(wanted, 0, 1))
            root.stretch((wanted - Springs.clamp(wanted, 0, 1)) * travel)
        }
        onReleased: finish(true)
        onCanceled: finish(false)

        function finish(click) {
            const waiting = holdTimer.running
            holdTimer.stop()
            if (root.liquidGlass) platter.glass.endPress()
            if (root.dragging) {
                root.settleLevel()
                root.dragging = false
            } else if (click && waiting || click && !root.ready) {
                root.toggled(!root.active)
            }
        }
    }

    Accessible.role: Accessible.Button
    Accessible.name: "Sing"
    Accessible.description: active ? Math.round(clampedLevel * 100) + (vocalsOnly ? " percent music" : " percent vocals")
        : download >= 0 ? "Downloading, " + Math.round(download * 100) + " percent" : "Off"
    Accessible.onPressAction: root.toggled(!root.active)
}
