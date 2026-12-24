pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import "SolariumSprings.js" as Springs

// LiquidGlassTabBar
// A frosted glass capsule tab bar with a sliding Liquid Glass lens over the
// active tab. The lens motion models iOS 26's tab bar: the lens
// follows a finger on a 0.2 s spring and settles on a tab on a 0.4 s spring
// (damping 0.85), lifts into a lens that hangs at least 220 ms, deforms with
// acceleration like liquid (stretching as it speeds up, squashing as it
// slows), and the whole bar swells on a bouncy press spring.
//
// Host supplies `tabDelegate` (a Component). The delegate root should declare:
//   property int tabIndex: 0
//   property var tabData: null
//   property color tint: "#ffffff"
//   property bool active: false
// Optional: `property bool compact: false` is set on the folded circle's icon.
// The bar renders the normal row with `contentColor` and a hidden tinted row
// with `accentColor` that the lens refracts.
Item {
    id: root

    property Item backdropSource: null
    property bool dark: true
    property var items: []
    property int currentIndex: 0
    property Component tabDelegate: null
    property color accentColor: "#0A84FF"
    property color contentColor: dark ? "#E6FFFFFF" : "#E6121214"
    property real barPadding: 4
    property real glassAppearance: 0.5
    // Widest the lens gets, in bar heights. 0 lets it fill its share of the bar.
    property real maxLensAspect: 2.0

    // 0 = full bar, 1 = a single glass circle holding the active tab (Apple
    // Music's "minimize on scroll"). Values past 1 / below 0 are spring overshoot.
    property real fold: 0
    property real foldedSize: 56
    property int foldedIndex: currentIndex
    readonly property real _f: Math.max(0, Math.min(1, fold))
    readonly property real _fo: Math.max(-0.04, Math.min(1.18, fold))
    readonly property real _glassW: Math.max(foldedSize * 0.86, width + (foldedSize - width) * _fo)
    readonly property real _glassH: Math.max(foldedSize * 0.9, height + (foldedSize - height) * _fo)
    readonly property bool folded: fold > 0.5

    signal selected(int index)
    signal expandRequested()

    // The whole bar swells while pressed (the platter), springing back with a bounce.
    transform: Scale {
        origin.x: root.width / 2
        origin.y: root.height / 2
        xScale: root.platterScale
        yScale: root.platterScale
    }

    implicitHeight: 64
    readonly property int count: items ? items.length : 0
    readonly property real innerW: Math.max(1, width - barPadding * 2)
    readonly property real innerH: Math.max(1, height - barPadding * 2)
    // Native layout: the lens is flush with the bar's rounded ends (same gap as
    // at the top), so its corners are concentric with the bar's. Tab centres are
    // spread so the first and last sit at lensW / 2 from the ends.
    readonly property real lensW: maxLensAspect > 0
        ? Math.min(innerH * maxLensAspect, innerW / Math.max(1, count)) : innerW / Math.max(1, count)
    readonly property real slotStep: count > 1 ? (innerW - lensW) / (count - 1) : 0
    readonly property real tabWidth: lensW

    // ---- Lens machine ----------------------------------------------------
    // Lens follow/settle, lift, acceleration-driven deformation and bar press.
    // Distances are px in this item; springs are (response seconds, damping ratio).
    readonly property real _outset: 16          // the lens grows by this much when lifted

    property real value: 0                      // lens position in tab units (derived)
    property real lensCx: 0                     // lens centre, px
    property real lensExpansion: 0              // 0..1 (overshoots with the spring)
    property real pressProgress: 0              // 0..1 glass/material mix
    property real flexSX: 1                     // acceleration-driven deformation
    property real flexSY: 1
    property real platterScale: 1               // whole-bar press swell

    property bool _active: false
    property bool _ready: false
    property int _selected: 0
    property bool _touching: false
    property bool _dragged: false
    property int _contactIndex: 0
    property int _highlighted: 0
    property real _contactOrigin: 0
    property bool _waiting: false               // lift waits for the lens to arrive
    property real _raisedAt: 0
    property real _lowerAt: -1                  // when the lift's hang timer fires

    property var _sX: null                      // lens centre
    property var _sSize: null                   // lift: size
    property var _sMat: null                    // lift: glass mix
    property var _sFw: null                     // deform: width factor
    property var _sFh: null                     // deform: height factor
    property var _sFd: null                     // deform: drift
    property var _sPlat: null                   // platter growth
    property var _dfm: ({ pos: null, vel: 0, acc: 0, sampled: false, elapsed: 0 })

    function _clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

    // 1 when the lens sits on tab `i`, fading to 0 half-way to the neighbour.
    function _lensOver(i) {
        return Math.max(0, 1 - Math.abs(value - i) * 1.5)
    }
    function _centre(i) { return barPadding + lensW / 2 + i * slotStep }

    // The committed tab wins where slots overlap, as UIKit's tab bar hit-testing does.
    function _tabAt(px) {
        var cur = _selected
        var s = barPadding + cur * slotStep
        if (px >= s && px < s + lensW) return cur
        for (var i = 0; i < count; ++i) {
            var x0 = barPadding + i * slotStep
            if (px >= x0 && px < x0 + lensW) return i
        }
        return -1
    }

    function _to(spring, target, response, zeta) {
        Springs.retargetAnalyticalSpring(spring, target, response, zeta)
        _active = true
    }

    function _travel(target, response) { _to(_sX, target, response, 0.85) }   // follow 0.2, settle 0.4

    function _liftPress(now) {
        _lowerAt = -1
        _raisedAt = now
        if (_sSize.target === 1) return
        _to(_sSize, 1, 0.25, 1.0)
        _to(_sMat, 1, 0.25, 1.0)
    }

    function _liftRelease(now) {
        if (_sSize.target === 1) _lowerAt = Math.max(now, _raisedAt + 220)
        _active = true
    }

    function _platterTo(pressed) {
        var longSide = Math.max(width, height)
        var s = _clamp((longSide - 44) / 116, 0, 1)
        if (pressed) _to(_sPlat, 1.065, 0.262 + 0.052 * s, 0.625)     // native bar swells ~6.5%
        else _to(_sPlat, 1.0, 0.4 - 0.04 * s, 0.375 + 0.225 * s)       // releases with a bounce
    }

    function _softLimit(x, low, high) {
        var edge = _clamp(x, low, high)
        var tail = (high - low) / 3
        return tail > 0 ? edge + tail * Math.tanh((0.55 * (x - edge)) / tail) : edge
    }

    function _deformReset() {
        _dfm = { pos: null, vel: 0, acc: 0, sampled: false, elapsed: 0 }
        _sFw.value = 1; _sFw.target = 1; _sFw.velocity = 0
        _sFh.value = 1; _sFh.target = 1; _sFh.velocity = 0
        _sFd.value = 0; _sFd.target = 0; _sFd.velocity = 0
    }

    // deform.ts: stretch/squash from the lens's acceleration, with a drift so the
    // trailing edge stays put.
    function _deform(dt, x, w, h) {
        var d = _dfm
        d.elapsed += dt
        var drawn = x + _sFd.value * _sFw.value
        if (d.pos === null || d.elapsed > 0.05 + 1e-9) {
            d.sampled = false; d.pos = drawn; d.vel = 0; d.acc = 0; d.elapsed = 0
        } else if (d.elapsed >= 0.4 / 120) {
            var next = d.pos + 0.3 * (drawn - d.pos)
            var weight = d.sampled ? 0.3 : 1
            var speed = d.vel + weight * ((next - d.pos) / d.elapsed - d.vel)
            var change = (Math.abs(speed) - Math.abs(d.vel)) / d.elapsed
            d.acc += weight * (change - d.acc)
            d.vel = speed; d.pos = next; d.sampled = true; d.elapsed = 0
        }
        Springs.stepAnalyticalSpring(_sFw, dt)
        Springs.stepAnalyticalSpring(_sFh, dt)
        Springs.stepAnalyticalSpring(_sFd, dt)
        var t = _clamp((Math.min(w, h) - 37) / 33, 0, 1)
        var movement = 10 + 90 * t
        var low = 0.9 - 0.15 * t
        var high = 1.1 + 0.05 * t
        var a = Math.abs(d.acc) < 0.001 ? 0 : d.acc / (2000 + 500 * t)
        var maxX = Math.min(high, 1 + movement / w)
        var minY = Math.max(low, 1 - movement / h)
        var sx = _softLimit(1 + a * (maxX - 1), Math.max(low, 1 - movement / w), maxX)
        var sy = _softLimit(1 + a * (minY - 1), minY, Math.min(high, 1 + movement / h))
        var dx = ((1 - sx) * w / 2) * (d.vel < -0.001 ? -1 : 1)
        var resp = 0.444 + 0.056 * t
        var zeta = 0.56 + 0.34 * t
        Springs.retargetAnalyticalSpring(_sFw, sx, resp, zeta)
        Springs.retargetAnalyticalSpring(_sFh, sy, resp, zeta)
        Springs.retargetAnalyticalSpring(_sFd, dx, resp, zeta)
    }

    function _lensPress(index, px) {
        _waiting = false
        _touching = true
        _dragged = false
        _contactIndex = index
        _highlighted = index
        _contactOrigin = px
        _platterTo(true)
        _travel(_centre(index), 0.4)
        _liftPress(Date.now())
    }

    function _lensMove(px) {
        if (!_touching) return
        var delta = px - _contactOrigin
        var next = _tabAt(px)
        if (next >= 0) _highlighted = next
        if (delta === 0 && !_dragged) return
        _dragged = true
        var half = lensW / 2
        var raw = _centre(_contactIndex) + delta
        _travel(_clamp(raw, half, Math.max(half, width - half)), 0.2)
    }

    function _lensRelease(commit) {
        if (!_touching) return
        var h = _highlighted
        _touching = false
        _platterTo(false)
        if (commit && h >= 0 && h < count) {
            var changed = h !== _selected
            _selected = h
            if (changed) selected(h)
        }
        _travel(_centre(_selected), 0.4)
        _waiting = _sSize.target === 1 && Math.abs(_sX.value - _sX.target) >= 8
        if (!_waiting) _liftRelease(Date.now())
    }

    // The selection changed from outside (the host's current tab).
    function _select(index) {
        if (_touching || index < 0 || index >= count) return
        _selected = index
        _travel(_centre(index), 0.4)
    }

    function _snapToSelected() {
        if (!_sX) return
        var c = _centre(_selected)
        _sX.value = c; _sX.target = c; _sX.velocity = 0
        lensCx = c
        value = _selected
    }

    onCurrentIndexChanged: if (_ready) _select(currentIndex)
    onWidthChanged: if (_ready && !_touching) _snapToSelected()
    onSlotStepChanged: if (_ready && !_touching) _snapToSelected()

    function _advance(frameDt) {
        var now = Date.now()
        var dt = Math.max(0.0001, Math.min(frameDt, 0.05))
        if (_lowerAt >= 0 && now >= _lowerAt) {
            _lowerAt = -1
            _to(_sSize, 0, 0.25, 1.0)
            _to(_sMat, 0, 0.4, 1.0)
        }
        Springs.stepAnalyticalSpring(_sX, dt)
        Springs.stepAnalyticalSpring(_sSize, dt)
        Springs.stepAnalyticalSpring(_sMat, dt)
        Springs.stepAnalyticalSpring(_sPlat, dt)
        if (_waiting && Math.abs(_sX.value - _sX.target) < 8) {
            _waiting = false
            _liftRelease(now)
        }
        var raised = _sSize.target === 1
        var liftMoving = _lowerAt >= 0 || !Springs.isAnalyticalSettled(_sSize, 0.0005, 0.002)
                         || !Springs.isAnalyticalSettled(_sMat, 0.0005, 0.002)
        if (raised || liftMoving)
            _deform(dt, _sX.value, lensW + _outset * (raised ? 1 : 0), innerH + _outset * (raised ? 1 : 0))
        else
            _deformReset()

        lensCx = _sX.value + _sFd.value * _sFw.value
        value = slotStep > 0 ? (_sX.value - _centre(0)) / slotStep : 0
        lensExpansion = _sSize.value
        pressProgress = _clamp(_sMat.value, 0, 1)
        flexSX = _sFw.value
        flexSY = _sFh.value
        platterScale = _sPlat.value

        var settled = Springs.isAnalyticalSettled(_sX, 0.02, 0.3)
                      && Springs.isAnalyticalSettled(_sSize, 0.0005, 0.002)
                      && Springs.isAnalyticalSettled(_sMat, 0.0005, 0.002)
                      && Springs.isAnalyticalSettled(_sPlat, 0.0003, 0.002)
                      && Springs.isAnalyticalSettled(_sFw, 0.0005, 0.002)
                      && Springs.isAnalyticalSettled(_sFh, 0.0005, 0.002)
                      && Springs.isAnalyticalSettled(_sFd, 0.01, 0.1)
        if (settled && !_touching && !_waiting && _lowerAt < 0) {
            _active = false
            _sX.value = _sX.target
            value = slotStep > 0 ? (_sX.target - _centre(0)) / slotStep : 0
            lensCx = _sX.target
        }
    }

    Component.onCompleted: {
        _selected = currentIndex
        var c = _centre(currentIndex)
        _sX = Springs.makeAnalyticalSpring(c, c, 0.4, 0.85)
        _sSize = Springs.makeAnalyticalSpring(0, 0, 0.25, 1.0)
        _sMat = Springs.makeAnalyticalSpring(0, 0, 0.25, 1.0)
        _sFw = Springs.makeAnalyticalSpring(1, 1, 0.5, 0.9)
        _sFh = Springs.makeAnalyticalSpring(1, 1, 0.5, 0.9)
        _sFd = Springs.makeAnalyticalSpring(0, 0, 0.5, 0.9)
        _sPlat = Springs.makeAnalyticalSpring(1, 1, 0.314, 0.625)
        lensCx = c
        value = currentIndex
        _ready = true
    }

    FrameAnimation {
        running: root._active
        onTriggered: root._advance(frameTime)
    }

    // ---- Visuals ----

    Item {
        id: visualRoot
        anchors.fill: parent

        SoftShadow {
            anchors.fill: glassBase
            radius: glassBase.height / 2
            blur: 22
            offsetY: 6
            color: "#38000000"
        }

        // Frosted glass capsule. Also the source the lens refracts.
        Item {
            id: glassBase
            // Pinned to the left while folding, but the overshoot (a circle smaller
            // than its final size, or a bar wider than full) is centred, so the
            // bounce squashes and stretches about the middle, not the left edge.
            x: _glassW < root.foldedSize ? (root.foldedSize - _glassW) / 2
               : (_glassW > root.width ? (root.width - _glassW) / 2 : 0)
            y: (root.height - root._glassH) / 2
            width: root._glassW
            height: root._glassH

            LiquidGlassView {
                id: bar
                anchors.fill: parent
                backdropSource: root.backdropSource
                material: "regular"
                dark: root.dark
                glassAppearance: root.glassAppearance
                cornerRadius: height / 2
                capturePad: 24
                liveCapture: true
                cornerRoundnessOverride: 2.0
                // Fixed raster so folding to a circle never reallocates the texture.
                fixedTextureWidth: root.width + 48
                fixedTextureHeight: root.height + 48
            }

            // Container tint so tab labels stay readable over busy pages.
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: root.dark ? Qt.rgba(0.075, 0.075, 0.085, 0.07) : Qt.rgba(0.98, 0.98, 1.0, 0.18)
            }
        }

        // Normal tab row
        Item {
            id: normalRow
            opacity: 1 - Math.max(0, Math.min(1, root._f * 4.5))
            visible: opacity > 0.01
            x: root.barPadding
            y: root.barPadding
            width: root.innerW
            height: root.innerH

            Repeater {
                model: root.items
                delegate: Item {
                    id: normalSlot
                    required property var modelData
                    required property int index
                    width: root.tabWidth
                    height: root.innerH
                    x: normalSlot.index * root.slotStep
                    opacity: 1 - root._lensOver(normalSlot.index)

                    Loader {
                        id: normalLoader
                        anchors.fill: parent
                        sourceComponent: root.tabDelegate
                    }
                    Binding {
                        target: normalLoader.item
                        property: "width"
                        value: normalSlot.width
                        when: normalLoader.status === Loader.Ready
                    }
                    Binding {
                        target: normalLoader.item
                        property: "height"
                        value: normalSlot.height
                        when: normalLoader.status === Loader.Ready
                    }
                    Binding {
                        target: normalLoader.item
                        property: "tabIndex"
                        value: normalSlot.index
                        when: normalLoader.status === Loader.Ready
                    }
                    Binding {
                        target: normalLoader.item
                        property: "tabData"
                        value: normalSlot.modelData
                        when: normalLoader.status === Loader.Ready
                    }
                    Binding {
                        target: normalLoader.item
                        property: "tint"
                        value: root.contentColor
                        when: normalLoader.status === Loader.Ready
                    }
                    Binding {
                        target: normalLoader.item
                        property: "active"
                        value: root.currentIndex === normalSlot.index
                        when: normalLoader.status === Loader.Ready
                    }
                }
            }
        }
    }

    // Accent-tinted icons shown where the lens is: each tab cross-fades to its
    // accent version as the lens passes over it, and swells with the press.
    Item {
        id: tintedRow
        x: root.barPadding
        y: root.barPadding
        width: root.innerW
        height: root.innerH
        z: 11
        opacity: normalRow.opacity * (1 - Math.min(1, root.pressProgress * 2.2))
        visible: opacity > 0.01

        Repeater {
            model: root.items
            delegate: Item {
                id: tintedSlot
                required property var modelData
                required property int index
                width: root.tabWidth
                height: root.innerH
                x: tintedSlot.index * root.slotStep
                opacity: root._lensOver(tintedSlot.index)
                scale: 1 + 0.22 * root.pressProgress
                transformOrigin: Item.Center

                Loader {
                    id: tintedLoader
                    anchors.fill: parent
                    sourceComponent: root.tabDelegate
                }
                Binding { target: tintedLoader.item; property: "width"; value: tintedSlot.width; when: tintedLoader.status === Loader.Ready }
                Binding { target: tintedLoader.item; property: "height"; value: tintedSlot.height; when: tintedLoader.status === Loader.Ready }
                Binding { target: tintedLoader.item; property: "tabIndex"; value: tintedSlot.index; when: tintedLoader.status === Loader.Ready }
                Binding { target: tintedLoader.item; property: "tabData"; value: tintedSlot.modelData; when: tintedLoader.status === Loader.Ready }
                Binding { target: tintedLoader.item; property: "tint"; value: root.accentColor; when: tintedLoader.status === Loader.Ready }
                Binding { target: tintedLoader.item; property: "active"; value: true; when: tintedLoader.status === Loader.Ready }
            }
        }
    }

    // What the held lens refracts: the real (sharp) page behind the bar, a
    // bar-level lift, and the accent-coloured tab row, which the lens magnifies.
    readonly property real _sceneMargin: 16
    property real _bx: 0
    property real _by: 0
    property real _bs: 1                        // the bar's size in the backdrop's px
    function _syncBackdropPos() {
        if (!backdropSource || !parent) return
        var p = parent.mapToItem(backdropSource, x, y)
        var q = parent.mapToItem(backdropSource, x + width, y)
        if (isFinite(p.x) && isFinite(p.y)) { _bx = p.x; _by = p.y }
        if (isFinite(q.x) && width > 0 && q.x > p.x) _bs = (q.x - p.x) / width
    }
    onBackdropSourceChanged: _syncBackdropPos()
    onXChanged: _syncBackdropPos()
    onYChanged: _syncBackdropPos()
    Timer {
        interval: 150
        repeat: true
        running: root.visible && root.backdropSource !== null
        onTriggered: root._syncBackdropPos()
    }

    Item {
        id: lensScene
        x: -root._sceneMargin
        y: -root._sceneMargin
        width: root.width + root._sceneMargin * 2
        height: root.height + root._sceneMargin * 2

        ShaderEffectSource {
            anchors.fill: parent
            visible: root.backdropSource !== null
            sourceItem: root.backdropSource
            sourceRect: Qt.rect(root._bx - root._sceneMargin * root._bs, root._by - root._sceneMargin * root._bs,
                                (root.width + root._sceneMargin * 2) * root._bs,
                                (root.height + root._sceneMargin * 2) * root._bs)
            live: true
            smooth: true
        }

        // The bar itself (frosted glass + tint), so the lens shows the tab bar
        // background through it, as the native one does.
        ShaderEffectSource {
            x: root._sceneMargin + glassBase.x
            y: root._sceneMargin + glassBase.y
            width: glassBase.width
            height: glassBase.height
            sourceItem: glassBase
            live: true
            smooth: true
        }

    }

    // The selected-colour tabs on their own transparent layer: the lens bends and
    // magnifies them on a separate map from the backdrop.
    Item {
        id: lensTabsScene
        x: lensScene.x
        y: lensScene.y
        width: lensScene.width
        height: lensScene.height

        Item {
            x: root._sceneMargin + root.barPadding
            y: root._sceneMargin + root.barPadding
            width: root.innerW
            height: root.innerH

            Repeater {
                model: root.items
                delegate: Item {
                    id: sceneSlot
                    required property var modelData
                    required property int index
                    width: root.tabWidth
                    height: root.innerH
                    x: sceneSlot.index * root.slotStep

                    Loader {
                        id: sceneLoader
                        anchors.fill: parent
                        sourceComponent: root.tabDelegate
                    }
                    Binding { target: sceneLoader.item; property: "width"; value: sceneSlot.width; when: sceneLoader.status === Loader.Ready }
                    Binding { target: sceneLoader.item; property: "height"; value: sceneSlot.height; when: sceneLoader.status === Loader.Ready }
                    Binding { target: sceneLoader.item; property: "tabIndex"; value: sceneSlot.index; when: sceneLoader.status === Loader.Ready }
                    Binding { target: sceneLoader.item; property: "tabData"; value: sceneSlot.modelData; when: sceneLoader.status === Loader.Ready }
                    Binding { target: sceneLoader.item; property: "tint"; value: root.accentColor; when: sceneLoader.status === Loader.Ready }
                    Binding { target: sceneLoader.item; property: "active"; value: true; when: sceneLoader.status === Loader.Ready }
                }
            }
        }
    }

    ShaderEffectSource {
        id: lensSceneCapture
        x: lensScene.x
        y: lensScene.y
        width: lensScene.width
        height: lensScene.height
        visible: false
        sourceItem: lensScene
        hideSource: true
        live: root.pressProgress > 0.001
        smooth: true
    }

    ShaderEffectSource {
        id: lensTabsCapture
        x: lensTabsScene.x
        y: lensTabsScene.y
        width: lensTabsScene.width
        height: lensTabsScene.height
        visible: false
        sourceItem: lensTabsScene
        hideSource: true
        live: root.pressProgress > 0.001
        smooth: true
    }

    // Lens capsule indicator. Sized in real px (no scale transform) so the shader's
    // edge bands keep their true widths while it grows and deforms.
    Item {
        id: lens
        readonly property real lensW: root.lensW
        width: (root.lensW + root._outset * root.lensExpansion) * root.flexSX
        height: (root.innerH + root._outset * root.lensExpansion) * root.flexSY
        x: root.lensCx - width / 2
        y: root.barPadding + root.innerH / 2 - height / 2
        z: 10
        opacity: 1 - Math.max(0, Math.min(1, root._f * 3))
        visible: root.count > 0 && root.tabDelegate !== null && opacity > 0.01

        SoftShadow {
            anchors.fill: parent
            radius: parent.height / 2
            blur: 16
            offsetY: 6
            color: "#66000000"
            opacity: Math.min(1, root.pressProgress) * 0.9
        }

        // Resting lens: a dark capsule over the frosted bar; the glass takes over as
        // it lifts.
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: root.dark ? Qt.rgba(0, 0, 0, 0.50) : Qt.rgba(0, 0, 0, 0.07)
            opacity: 1 - Math.min(1, root.pressProgress * 4)
        }

        ShaderEffect {
            id: lensFx
            anchors.fill: parent
            blending: true
            opacity: Math.min(1, root.pressProgress * 4)
            visible: root.backdropSource !== null && opacity > 0.004
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/tab_lens.frag.qsb"

            property var backdropTex: lensSceneCapture
            property var tabsTex: lensTabsCapture
            property vector2d lensSize: Qt.vector2d(Math.max(1, lens.width), Math.max(1, lens.height))
            property vector2d lensPos: Qt.vector2d(lens.x, lens.y)
            property vector2d sceneOrigin: Qt.vector2d(lensScene.x, lensScene.y)
            property vector2d sceneSize: Qt.vector2d(Math.max(1, lensScene.width), Math.max(1, lensScene.height))
            property real lift: root.pressProgress
            property real expansion: root.lensExpansion
            property real magnify: 1 + 0.16 * root.lensExpansion
        }
    }

    // Folded state: the active tab alone inside the glass circle.
    Item {
        id: foldedHost
        x: 0
        y: (root.height - root.foldedSize) / 2
        width: root.foldedSize
        height: root.foldedSize
        z: 12
        opacity: Math.max(0, Math.min(1, (root._f - 0.06) / 0.22))
        visible: opacity > 0.01
        scale: 0.8 + 0.2 * Math.max(0, Math.min(1.12, root.fold))

        Loader {
            id: foldedLoader
            anchors.fill: parent
            sourceComponent: root.tabDelegate
        }
        Binding { target: foldedLoader.item; property: "width"; value: foldedHost.width; when: foldedLoader.status === Loader.Ready }
        Binding { target: foldedLoader.item; property: "height"; value: foldedHost.height; when: foldedLoader.status === Loader.Ready }
        Binding { target: foldedLoader.item; property: "tabIndex"; value: root.foldedIndex; when: foldedLoader.status === Loader.Ready }
        Binding { target: foldedLoader.item; property: "tabData"; value: root.items[root.foldedIndex]; when: foldedLoader.status === Loader.Ready }
        Binding { target: foldedLoader.item; property: "tint"; value: root.accentColor; when: foldedLoader.status === Loader.Ready }
        Binding { target: foldedLoader.item; property: "active"; value: true; when: foldedLoader.status === Loader.Ready }
        Binding { target: foldedLoader.item; property: "compact"; value: true; when: foldedLoader.status === Loader.Ready }
    }

    // Touch / mouse interaction
    MouseArea {
        id: touch
        x: root.barPadding
        y: root.barPadding
        width: root.folded ? root.foldedSize : root.innerW
        height: root.innerH
        z: 20
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: Qt.PointingHandCursor

        onClicked: if (root.folded) root.expandRequested()

        onPressed: function(ev) {
            if (root.count <= 0 || root.folded) return
            var px = ev.x + root.barPadding
            var idx = root._tabAt(px)
            if (idx < 0) return
            root._lensPress(idx, px)
        }
        onPositionChanged: function(ev) {
            if (!root._touching || root.folded) return
            root._lensMove(ev.x + root.barPadding)
        }
        onReleased: root._lensRelease(true)
        onCanceled: root._lensRelease(false)
    }
}
