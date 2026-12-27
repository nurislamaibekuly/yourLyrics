import QtQuick
import QtQuick.Effects
import "../solarium"
import "../solarium/SolariumSprings.js" as Springs

// Sing mode button and vocal slider, ported from yourMusic's VoiceIsolationControl.
// Three springy shapes, growing up and left from the bottom-right corner:
//   off       round button with the microphone and sparkles
//   on        tall capsule filled to the level of the part being turned down
//   dragging  big capsule; dragging to the top (the full song) switches Sing mode off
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

    readonly property real targetWidth: active && enlarged ? 76 : 38
    readonly property real targetHeight: active ? (enlarged ? 172 : 88) : 38
    property real shapeWidth: 38
    property real shapeHeight: 38
    property var widthSpring: null
    property var heightSpring: null
    readonly property real grown: Springs.clamp((shapeWidth - 38) / 38, 0, 1)
    readonly property real opened: Springs.clamp((shapeHeight - 38) / 50, 0, 1)

    width: shapeWidth * unit
    height: shapeHeight * unit
    x: anchorRight - width
    y: anchorBottom - height

    // At the top the song is as it is, so Sing mode has nothing to do.
    function settleLevel() {
        if (clampedLevel < 0.995) return
        toggled(false)
        levelReset()
    }

    function morph() {
        const aim = function (spring, from, to) {
            if (!spring)
                return Springs.makeAnalyticalSpring(from, to, 0.34, 0.74)
            Springs.retargetAnalyticalSpring(spring, to, 0.34, 0.74)
            return spring
        }
        widthSpring = aim(widthSpring, shapeWidth, targetWidth)
        heightSpring = aim(heightSpring, shapeHeight, targetHeight)
        morphing.running = true
    }
    onTargetWidthChanged: morph()
    onTargetHeightChanged: morph()
    Component.onCompleted: {
        shapeWidth = targetWidth
        shapeHeight = targetHeight
        widthSpring = null
        heightSpring = null
        morphing.running = false
    }
    FrameAnimation {
        id: morphing
        onTriggered: {
            const w = root.widthSpring
            const h = root.heightSpring
            if (!w || !h) { running = false; return }
            const dt = Math.min(frameTime, 0.05)
            Springs.stepAnalyticalSpring(w, dt)
            Springs.stepAnalyticalSpring(h, dt)
            if (Springs.isAnalyticalSettled(w, 0.02, 0.05) && Springs.isAnalyticalSettled(h, 0.02, 0.05)) {
                root.shapeWidth = w.target
                root.shapeHeight = h.target
                root.widthSpring = null
                root.heightSpring = null
                running = false
            } else {
                root.shapeWidth = w.value
                root.shapeHeight = h.value
            }
        }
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

    GlassPillSurface {
        id: platter
        anchors.fill: parent
        backdropSource: root.backdropSource
        liquidGlass: root.liquidGlass
        dark: true
        pressScaleAmount: 0.06
        pressTranslateAmount: 5.0
    }

    // A microphone, or a note when the slider sets the music. Off, it is always the
    // microphone. Three sparkles twinkle while Sing mode is on.
    readonly property real symbolSize: (18 + 9 * grown) * unit
    property real twinkle: 0.5
    property real noted: active && vocalsOnly ? 1 : 0
    Behavior on noted { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    property real bounce: 0
    SequentialAnimation on twinkle {
        running: root.active && root.visible
        loops: Animation.Infinite
        NumberAnimation { to: 1; duration: 1350; easing.type: Easing.InOutQuad }
        NumberAnimation { to: 0; duration: 1350; easing.type: Easing.InOutQuad }
    }
    SequentialAnimation {
        id: bounceAnim
        NumberAnimation { target: root; property: "bounce"; to: 1; duration: 130; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "bounce"; to: 0; duration: 320; easing.type: Easing.OutBack }
    }

    // The symbol files hold a 128 pt symbol in a 192 px square.
    component Sparkle: Image {
        property real points: 0.4
        property real dx: 0
        property real dy: 0
        property real glow: 1.0
        width: root.symbolSize * points * 1.5
        height: width
        x: (parent.width - width) / 2 + dx * root.symbolSize
        y: (parent.height - height) / 2 + dy * root.symbolSize
        source: "qrc:/icons/sf-sparkle.png"
        smooth: true
        mipmap: true
        scale: root.active ? 0.8 + 0.38 * glow : 1.0
        opacity: root.active ? 0.6 + 0.4 * glow : 0.92
    }
    component Microphone: Item {
        id: mic
        property color tint: "#ffffff"
        width: root.symbolSize * 1.6
        height: width
        x: (root.width - width) / 2
        // Centred in the round button, resting near the bottom once it opens.
        readonly property real restY: {
            const centred = (root.height - height) / 2
            const resting = root.height - height - (8 + 9 * root.grown) * root.unit
            return centred + (resting - centred) * root.opened - root.bounce * root.symbolSize * 0.16
        }
        scale: 1.0 + 0.04 * root.grown + 0.12 * root.bounce

        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale),
                                   Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale))
        layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: mic.tint
        }

        Image {
            anchors.centerIn: parent
            width: root.symbolSize * 1.5
            height: width
            source: "qrc:/icons/sf-music-mic.png"
            smooth: true
            mipmap: true
            opacity: 1.0 - root.noted
            scale: 1.0 - 0.4 * root.noted
        }
        Image {
            anchors.centerIn: parent
            width: root.symbolSize * 1.5
            height: width
            source: "qrc:/icons/sf-music-note.png"
            smooth: true
            mipmap: true
            visible: opacity > 0.001
            opacity: root.noted
            scale: 0.6 + 0.4 * root.noted
        }
        Sparkle { points: 0.44; dx: -0.44; dy: -0.34; glow: root.twinkle }
        Sparkle { points: 0.38; dx: 0.06; dy: 0.48; glow: 1.0 - root.twinkle }
        Sparkle { points: 0.30; dx: 0.44; dy: 0.14; glow: root.twinkle }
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

    // White on the glass, down to the top of the fill.
    Item {
        width: root.width
        height: root.height - (fill.visible ? fill.height : 0)
        clip: fill.visible
        Microphone {
            y: restY
            opacity: 0.95
            tint: root.active ? "#ffffff" : Qt.tint("#ffffff", Qt.rgba(0.07, 0.07, 0.08, root.focusProgress))
        }
    }

    // The vocal level: the bottom part of a full capsule, so its ends stay round.
    // The microphone turns dark where the fill covers it.
    Item {
        id: fill
        width: root.width
        readonly property bool loading: root.download >= 0 && !root.active
        height: root.height * (loading ? root.download : root.clampedLevel * root.opened)
        y: root.height - height
        visible: height > 0.5
        clip: true

        Rectangle {
            y: -fill.y
            width: root.width
            height: root.height
            radius: Math.min(width, height) / 2
            color: "#ffffff"
            opacity: 0.62 + 0.34 * root.grown
            antialiasing: true
        }
        Microphone { y: restY - fill.y; tint: "#000000"; opacity: 0.78 }
    }
    onActiveChanged: if (active) bounceAnim.restart()

    MouseArea {
        anchors.fill: parent
        preventStealing: true
        cursorShape: Qt.ArrowCursor
        property real startX: 0
        property real startY: 0
        property real startLevel: 0

        function start(p) {
            startX = p.x
            startY = p.y
            startLevel = root.clampedLevel
        }
        function glassPoint(ev) { return mapToItem(platter.glass, ev.x, ev.y) }

        onPressed: function (ev) {
            const p = mapToItem(root.parent, ev.x, ev.y)
            start(p)
            if (root.liquidGlass)
                platter.glass.beginPress(p.x, p.y, glassPoint(ev).x, glassPoint(ev).y)
        }
        onPositionChanged: function (ev) {
            if (!pressed) return
            const p = mapToItem(root.parent, ev.x, ev.y)
            if (root.liquidGlass)
                platter.glass.updatePress(p.x, p.y, glassPoint(ev).x, glassPoint(ev).y)
            const moved = Math.hypot(p.x - startX, p.y - startY)
            if (!root.dragging) {
                if (moved <= (root.active ? 4 : 10)) return
                if (!root.active) {
                    // There is a question to answer first; a click asks it.
                    if (!root.ready) return
                    root.toggled(true)
                }
                root.dragging = true
                start(p)
                return
            }
            root.levelEdited(Springs.clamp(startLevel - (p.y - startY) / (152 * root.unit), 0, 1))
        }
        onReleased: finish(true)
        onCanceled: finish(false)

        function finish(click) {
            if (root.liquidGlass) platter.glass.endPress()
            if (root.dragging) {
                root.dragging = false
                root.settleLevel()
            } else if (click) {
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
