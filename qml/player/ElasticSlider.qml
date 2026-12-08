pragma ComponentBehavior: Bound

import QtQuick
import "../solarium/SolariumSprings.js" as Springs

// Elastic capsule slider: grows on press, follows the finger relatively, and
// stretches / narrows when dragged past either end.
//
// Geometry: this item is the whole track region. At rest the capsule is inset
// by growth + maxStretch on each side; while active only by maxStretch, minus
// any overdrag stretch. Labels live outside; position them with
// leadingLabelShift / trailingLabelShift (0 at rest, outward while active).
Item {
    id: root

    property real value: 0
    property real from: 0
    property real to: 1

    property real activeHeight: 17
    property real inactiveHeight: 7
    property real growth: 9
    property real stretchNarrowing: 4
    property real maxStretch: 9
    property real pushStretchRatio: 0.2
    property real pullStretchRatio: 0.5

    property color minimumTrackActiveColor: "#ffffff"
    property color minimumTrackInactiveColor: Qt.rgba(1, 1, 1, 0.62)
    property color maximumTrackColor: Qt.rgba(1, 1, 1, 0.22)
    // "normal" or "plusLighter". Applies to the track always and to the fill
    // while inactive; the active fill draws normally.
    property string blendMode: "normal"
    readonly property bool _plusLighter: blendMode === "plusLighter"

    readonly property bool isActive: dragArea.pressed
    // Live value while dragging, committed value otherwise
    readonly property real displayValue: isActive ? _dragValue : value

    signal moved(real value)        // every drag step
    signal released(real value)     // drag finished
    signal pressedAt(real value)    // drag started

    readonly property real leadingLabelShift: (_pad - growth) - _lead
    readonly property real trailingLabelShift: (growth - _pad) + _trail

    implicitHeight: activeHeight

    // ---- drag state ----
    property real _dragValue: value
    property real _lastStored: value
    property real _stretching: 0

    readonly property real _range: Math.max(1e-9, to - from)
    function _normalized(v) { return (v - from) / _range }
    function _trackWidth(active) {
        return Math.max(0, width - maxStretch * 2 - (active ? 0 : growth * 2))
    }

    readonly property real _normStretch: {
        if (maxStretch === 0) return 0
        const tw = _trackWidth(true)
        if (tw === 0 || width <= maxStretch * 2) return 0
        const m = maxStretch / tw / pushStretchRatio
        return Math.max(-m, Math.min(m, _stretching)) / m
    }
    readonly property real _targetLead: {
        const s = Math.abs(_normStretch) * maxStretch
        return _normStretch < 0 ? s : -s * pullStretchRatio
    }
    readonly property real _targetTrail: {
        const s = Math.abs(_normStretch) * maxStretch
        return _stretching > 0 ? s : -s * pullStretchRatio
    }
    readonly property real _targetPad: isActive ? 0 : growth
    readonly property real _targetH: isActive
        ? activeHeight - Math.abs(_normStretch) * stretchNarrowing
        : inactiveHeight

    // ---- press/release animation: smooth(duration 0.3, extraBounce 0.3) ----
    // Changes made in the same step as press/release spring from where they
    // were; changes made while dragging apply directly.
    property real _mix: 1
    property var _spring: null
    property var _from: ({ pad: growth, lead: 0, trail: 0, h: inactiveHeight, c: 0 })
    readonly property real _activeColorMix: isActive ? 1 : 0

    function _blend(a, b) { return a + (b - a) * _mix }
    readonly property real _pad: _blend(_from.pad, _targetPad)
    readonly property real _lead: _blend(_from.lead, _targetLead)
    readonly property real _trail: _blend(_from.trail, _targetTrail)
    readonly property real _h: Math.max(0, _blend(_from.h, _targetH))
    readonly property real _colorMix: _blend(_from.c, _activeColorMix)

    onIsActiveChanged: {
        _from = { pad: _pad, lead: _lead, trail: _trail, h: _h, c: _colorMix }
        _mix = 0
        _spring = Springs.makeAnalyticalSpring(0, 1, 0.3, 0.7)
        mixAnim.running = true
    }
    FrameAnimation {
        id: mixAnim
        onTriggered: {
            const s = root._spring
            if (!s) { running = false; return }
            Springs.stepAnalyticalSpring(s, Math.min(frameTime, 0.05))
            if (Springs.isAnalyticalSettled(s, 0.0005, 0.002)) {
                root._mix = 1
                root._spring = null
                running = false
            } else {
                root._mix = s.value
            }
        }
    }

    // ---- drawing ----
    Item {
        id: capsule
        x: root._pad + root.maxStretch - root._lead
        width: Math.max(0, root.width - 2 * (root._pad + root.maxStretch) + root._lead + root._trail)
        height: root._h
        anchors.verticalCenter: parent.verticalCenter

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: root.maximumTrackColor
            layer.enabled: root._plusLighter
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        // Fill: the same capsule, masked to the leading fillWidth
        Item {
            clip: true
            layer.enabled: root._plusLighter && !root.isActive
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
            width: Math.min(parent.width, Math.max(0,
                root._normalized(root.displayValue) * (root.width - 2 * (root._pad + root.maxStretch))
                - root._lead + root._trail))
            height: parent.height
            Rectangle {
                width: capsule.width
                height: capsule.height
                radius: height / 2
                color: Qt.rgba(
                    root.minimumTrackInactiveColor.r + (root.minimumTrackActiveColor.r - root.minimumTrackInactiveColor.r) * root._colorMix,
                    root.minimumTrackInactiveColor.g + (root.minimumTrackActiveColor.g - root.minimumTrackInactiveColor.g) * root._colorMix,
                    root.minimumTrackInactiveColor.b + (root.minimumTrackActiveColor.b - root.minimumTrackInactiveColor.b) * root._colorMix,
                    root.minimumTrackInactiveColor.a + (root.minimumTrackActiveColor.a - root.minimumTrackInactiveColor.a) * root._colorMix)
            }
        }
    }

    // ---- input: relative drag, zero minimum distance ----
    MouseArea {
        id: dragArea
        anchors.fill: parent
        anchors.topMargin: -12
        anchors.bottomMargin: -12
        preventStealing: true
        property real startX: 0

        onPressed: function (ev) {
            startX = ev.x
            root._lastStored = root.value
            root._dragValue = root.value
            root._stretching = 0
            root.pressedAt(root.value)
        }
        onPositionChanged: function (ev) {
            if (!pressed) return
            const progress = ((ev.x - startX) / Math.max(1, root._trackWidth(true))) * root._range + root._lastStored
            const clamped = Math.max(root.from, Math.min(root.to, progress))
            if (progress < root.from)
                root._stretching = root._normalized(progress)            // (progress - from) / range
            else if (progress > root.to)
                root._stretching = root._normalized(progress) - 1.0       // (progress - to) / range
            else
                root._stretching = 0
            root._dragValue = clamped
            root.moved(clamped)
        }
        function finish() {
            root._lastStored = root._dragValue
            root._stretching = 0
            root.released(root._dragValue)
        }
        onReleased: finish()
        onCanceled: finish()
    }
}
