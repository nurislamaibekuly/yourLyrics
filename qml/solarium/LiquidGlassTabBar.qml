pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import YourLyrics 1.0

Item {
    id: root

    property Item backdropSource: null
    property bool dark: true
    property var items: []
    property int currentIndex: 0
    property Component tabDelegate: null
    property color accentColor: "#ffffff"
    property color contentColor: dark ? "#E6FFFFFF" : "#E6121214"
    property real barPadding: 4
    property real glassAppearance: 0.5
    property real maxLensAspect: 2.0

    property real fold: 0
    property real foldedSize: 56
    property int foldedIndex: currentIndex
    readonly property real _f: Math.max(0, Math.min(1, fold))
    readonly property real _fo: Math.max(-0.04, Math.min(1.18, fold))
    readonly property real _glassW: _f > 0.001 ? Math.max(foldedSize * 0.86, width + (foldedSize - width) * _fo) : width
    readonly property real _glassH: _f > 0.001 ? Math.max(foldedSize * 0.9, height + (foldedSize - height) * _fo) : height
    readonly property bool folded: fold > 0.5

    signal selected(int index)
    signal expandRequested()

    implicitHeight: 64
    readonly property int count: items ? items.length : 0
    readonly property real innerW: Math.max(1, width - barPadding * 2)
    readonly property real innerH: Math.max(1, height - barPadding * 2)
    readonly property real lensW: maxLensAspect > 0
        ? Math.min(innerH * maxLensAspect, innerW / Math.max(1, count))
        : innerW / Math.max(1, count)
    readonly property real slotStep: count > 1 ? (innerW - lensW) / (count - 1) : 0
    readonly property real tabWidth: lensW

    property real targetIndex: currentIndex
    property bool holdingBlob: false

    onCurrentIndexChanged: {
        if (!touch.dragged)
            targetIndex = currentIndex
    }

    Spring { id: v; damping: 1.0; stiffness: 1000; Component.onCompleted: snap(root.currentIndex) }
    onTargetIndexChanged: v.target = targetIndex

    readonly property real activeThreshold: Math.max(0.025, Math.max(1, root.count - 1) * 0.025)
    readonly property bool active: root.holdingBlob || Math.abs(v.value - v.target) > root.activeThreshold
    readonly property real maxOverhang: 12.0
    readonly property real targetScaleX: Math.min(78.0 / 56.0, (root.width + maxOverhang * 2.0) / Math.max(1.0, root.lensW))
    readonly property real targetScaleY: Math.max(78.0 / 56.0, (root.height + 16.0) / Math.max(1.0, root.innerH))
    readonly property real lensGlowRadius: Math.max(root.lensW * targetScaleX, root.innerH * targetScaleY) * 0.72

    Spring { id: p; damping: 1.0; stiffness: 1000; target: root.active ? 1.0 : 0.0 }
    Spring { id: glowP; damping: 0.5; stiffness: 300; target: root.holdingBlob ? 1.0 : 0.0 }
    Spring { id: sx; damping: 0.6; stiffness: 250; Component.onCompleted: snap(1.0); target: root.active ? root.targetScaleX : 1.0 }
    Spring { id: sy; damping: 0.7; stiffness: 250; Component.onCompleted: snap(1.0); target: root.active ? root.targetScaleY : 1.0 }
    Spring { id: vel; damping: 0.5; stiffness: 300; target: v.velocity }
    Spring { id: pan; damping: 1.0; stiffness: 300 }

    readonly property bool animating: root.holdingBlob || v.running || p.running || glowP.running || sx.running || sy.running || vel.running || pan.running
    readonly property real panFrac: Math.max(-1, Math.min(1, pan.value / Math.max(1, width)))
    readonly property real shift: Math.min(4.0, root.barPadding) * Math.sign(panFrac) * (1.0 - Math.pow(1.0 - Math.abs(panFrac), 2))
    readonly property color containerColor: dark
        ? Qt.rgba(0.07, 0.07, 0.08, 0.30 + 0.16 * glassAppearance)
        : Qt.rgba(0.98, 0.98, 0.99, 0.34 + 0.16 * glassAppearance)

    function _tabAt(px) {
        if (count <= 0) return -1
        if (slotStep <= 0) return 0
        const idx = Math.round((px - barPadding - lensW * 0.5) / slotStep)
        return Math.max(0, Math.min(count - 1, idx))
    }

    SoftShadow {
        anchors.fill: glassBase
        radius: glassBase.height * 0.5
        blur: 22
        offsetY: 6
        color: "#38000000"
    }

    Item {
        id: glassBase
        x: (root._glassW < root.foldedSize
            ? (root.foldedSize - root._glassW) * 0.5
            : (root._glassW > root.width ? (root.width - root._glassW) * 0.5 : 0)) + root.shift
        y: (root.height - root._glassH) * 0.5
        width: root._glassW
        height: root._glassH

        LiquidGlassView {
            id: barGlass
            anchors.fill: parent
            scale: 1.0 + (16.0 / Math.max(1, width)) * p.value
            backdropSource: root.backdropSource
            material: "regular"
            dark: root.dark
            glassAppearance: root.glassAppearance
            cornerRadius: height * 0.5
            capturePad: 24
            liveCapture: true
            fixedTextureWidth: root.width + 48
            fixedTextureHeight: root.height + 48
            blurOverride: 8.0
            refHOverride: 24.0
            refAOverride: 24.0
            saturationOverride: 1.5
            surfaceColor: root.containerColor
            pressProgress: glowP.value
            pressGlowRadius: root.lensGlowRadius
            touchPoint: Qt.vector2d(root.barPadding + v.value * root.slotStep + root.lensW * 0.5, height * 0.5)
        }

        Item {
            id: normalRow
            opacity: 1.0 - Math.max(0, Math.min(1, root._f * 4.5))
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
                    opacity: 1.0 - Math.max(0.0, 1.0 - Math.abs(v.value - normalSlot.index) * 1.6)

                    Loader {
                        id: normalLoader
                        anchors.fill: parent
                        sourceComponent: root.tabDelegate
                    }
                    Binding { target: normalLoader.item; property: "width"; value: normalSlot.width; when: normalLoader.status === Loader.Ready }
                    Binding { target: normalLoader.item; property: "height"; value: normalSlot.height; when: normalLoader.status === Loader.Ready }
                    Binding { target: normalLoader.item; property: "tabIndex"; value: normalSlot.index; when: normalLoader.status === Loader.Ready }
                    Binding { target: normalLoader.item; property: "tabData"; value: normalSlot.modelData; when: normalLoader.status === Loader.Ready }
                    Binding { target: normalLoader.item; property: "tint"; value: root.contentColor; when: normalLoader.status === Loader.Ready }
                    Binding { target: normalLoader.item; property: "active"; value: root.currentIndex === normalSlot.index; when: normalLoader.status === Loader.Ready }
                }
            }
        }
    }

    Item {
        id: tinted
        x: root.barPadding + root.shift
        y: root.barPadding
        width: root.innerW
        height: root.innerH
        visible: false

        LiquidGlassView {
            anchors.fill: parent
            offscreen: true
            backdropSource: root.backdropSource
            material: "regular"
            dark: root.dark
            glassAppearance: root.glassAppearance
            cornerRadius: height * 0.5
            capturePad: 20
            liveCapture: root.animating || p.value > 0.005
            blurOverride: 8.0
            refHOverride: 24.0 * p.value
            refAOverride: 24.0 * p.value
            saturationOverride: 1.5
            surfaceColor: root.containerColor
            highlightAlpha: p.value
            pressProgress: glowP.value
            pressGlowRadius: root.lensGlowRadius
            touchPoint: Qt.vector2d(v.value * root.slotStep + root.lensW * 0.5, height * 0.5)
        }

        Repeater {
            model: root.items
            delegate: Item {
                id: tintedSlot
                required property var modelData
                required property int index
                width: root.tabWidth
                height: root.innerH
                x: tintedSlot.index * root.slotStep
                scale: 1.0 + 0.18 * p.value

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

    Item {
        id: blob
        readonly property real s: vel.value / 10.0
        readonly property real velScaleX: 1.0 / (1.0 - Math.max(-0.2, Math.min(0.2, s * 0.75)))
        readonly property real velScaleY: 1.0 - Math.max(-0.2, Math.min(0.2, s * 0.25))
        readonly property real curScaleX: sx.value * velScaleX
        readonly property real curScaleY: sy.value * velScaleY
        readonly property real visualGrowX: root.lensW * Math.max(0.0, curScaleX - 1.0) * 0.5
        readonly property real rawX: root.barPadding + v.value * root.slotStep + root.shift
        readonly property real boundMinX: visualGrowX - root.maxOverhang
        readonly property real boundMaxX: root.width - root.lensW - visualGrowX + root.maxOverhang
        readonly property real clampedX: boundMinX <= boundMaxX
            ? Math.max(boundMinX, Math.min(boundMaxX, rawX))
            : (root.width - root.lensW) * 0.5
        x: rawX + (clampedX - rawX) * p.value
        y: root.barPadding
        width: root.lensW
        height: root.innerH
        z: 10
        opacity: 1.0 - Math.max(0, Math.min(1, root._f * 3.0))
        visible: root.count > 0 && root.tabDelegate !== null && opacity > 0.01

        transform: Scale {
            origin.x: blob.width * 0.5
            origin.y: blob.height * 0.5
            xScale: blob.curScaleX
            yScale: blob.curScaleY
        }

        SoftShadow {
            anchors.fill: parent
            radius: parent.height * 0.5
            blur: 24
            offsetY: 4
            color: "#1a000000"
            opacity: p.value
        }

        LiquidGlassView {
            id: blobGlass
            anchors.fill: parent
            backdropSource: root.backdropSource
            material: "thumb"
            dark: root.dark
            cornerRadius: height * 0.5
            capturePad: 20
            magnification: 1.0
            liveCapture: true
            blurOverride: 0.0
            saturationOverride: 1.0

            extraItem: tinted
            extraLive: root.animating || p.value > 0.005
            extraRect: Qt.rect(
                blob.width * 0.5 + (tinted.x - (blob.x + blob.width * 0.5)) / Math.max(0.01, blob.curScaleX),
                blob.height * 0.5 + (tinted.y - (blob.y + blob.height * 0.5)) / Math.max(0.01, blob.curScaleY),
                tinted.width / Math.max(0.01, blob.curScaleX),
                tinted.height / Math.max(0.01, blob.curScaleY)
            )

            refHOverride: 10.0 * p.value
            refAOverride: 14.0 * p.value
            chroma: true
            highlightAlpha: p.value
            ambientHighlight: false
            highlightWidth: 0.5
            innerShadowAlpha: p.value
            innerShadowRadius: 8.0 * p.value
            surfaceColor: root.dark
                ? Qt.rgba(1, 1, 1, 0.1 * (1.0 - p.value))
                : Qt.rgba(0, 0, 0, 0.1 * (1.0 - p.value))
            surface2Color: Qt.rgba(0, 0, 0, 0.03 * p.value)
        }
    }

    Item {
        id: foldedHost
        x: 0
        y: (root.height - root.foldedSize) * 0.5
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

        property real startX: 0
        property real lastX: 0
        property int pressedTab: 0
        property bool dragged: false

        onClicked: if (root.folded) root.expandRequested()

        onPressed: function (ev) {
            if (root.count <= 0 || root.folded) return
            const px = ev.x + root.barPadding
            startX = px
            lastX = px
            dragged = false
            pressedTab = root._tabAt(px)
            if (pressedTab === root.currentIndex)
                root.holdingBlob = true
        }

        onPositionChanged: function (ev) {
            if (!pressed || root.count <= 0 || root.folded) return
            const px = ev.x + root.barPadding
            if (!dragged && Math.abs(px - startX) > 3) {
                dragged = true
                root.holdingBlob = true
                lastX = px
                if (pressedTab !== root.currentIndex && root.slotStep > 0) {
                    const f = (px - root.barPadding - root.lensW * 0.5) / root.slotStep
                    root.targetIndex = Math.max(0, Math.min(root.count - 1, f))
                }
                return
            }
            if (dragged && root.slotStep > 0) {
                const dx = px - lastX
                root.targetIndex = Math.max(0, Math.min(root.count - 1, root.targetIndex + dx / root.slotStep))
                pan.snap(pan.value + dx)
                lastX = px
            }
        }

        onReleased: {
            if (root.count <= 0 || root.folded) return
            if (dragged) {
                const next = Math.max(0, Math.min(root.count - 1, Math.round(root.targetIndex)))
                root.targetIndex = next
                pan.target = 0
                if (next !== root.currentIndex)
                    root.selected(next)
            } else if (pressedTab >= 0 && pressedTab !== root.currentIndex) {
                root.targetIndex = pressedTab
                root.selected(pressedTab)
            }
            dragged = false
            root.holdingBlob = false
        }

        onCanceled: {
            dragged = false
            root.targetIndex = root.currentIndex
            pan.target = 0
            root.holdingBlob = false
        }
    }
}
