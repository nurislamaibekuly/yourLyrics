pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "../player"
import "../solarium"
import "../solarium/SolariumSprings.js" as Springs
import "../solarium/MenuMorph.js" as MenuMorph
import "../solarium/Popover.js" as Popover

// Dual-mode pull-down menu porting both:
// 1. Solarium Liquid Glass MenuView (2-blob droplet morph via MenuMorph.js)
// 2. Non-LiquidGlass iOS 18 frosted MenuView (spring scale + blurred backdrop)
Item {
    id: root

    required property var theme
    property Item backdropSource: null
    property bool liquidGlass: true
    property string menuTheme: "dark" // "dark" | "light"
    // Set for one opening through openAt's options: something above the rows, and roomier rows.
    property Component header: null
    property real headerHeight: 0
    property real rowHeight: 44
    property real wideWidth: 0
    // Grows out of its button in one piece and dissolves in place, instead of the droplet.
    property bool popover: false
    property real livePopGlass: 1
    property real livePopBody: 1
    property real liveHaze: 0 // how far the page around it is out of focus
    property real minFrost: 0 // how clear the glass may be at most, 0 to 1
    // Icons get room of their own, so the words keep theirs.
    readonly property bool hasIcons: (items || []).some(item => Boolean(item.symbol || item.image))
    property real menuWidth: wideWidth > 0 ? wideWidth : (liquidGlass ? 228 : 200) + (hasIcons ? 30 : 0)
    readonly property real rowsTop: (liquidGlass ? 12 : 0) + headerHeight
    // New rows fade in where the old ones were.
    property real swapAlpha: 1
    NumberAnimation { id: swapFade; target: root; property: "swapAlpha"; from: 0; to: 1; duration: 220; easing.type: Easing.OutCubic }
    property rect anchorRect
    property real gap: liquidGlass ? 0 : 8
    property real edge: liquidGlass ? 12 : 8
    property real menuRadius: liquidGlass ? 32 : 14
    property real startScale: 0.3
    property real springResponse: 0.38
    property real springDamping: 0.78
    property string placement: "bottom-end"
    property var items: []

    readonly property bool isOpen: menuState === "open"
    property string menuState: "closed" // "closed" | "open" | "closing"
    property int activeIndex: -1
    property var pendingCallback: null

    // Theme tokens
    readonly property bool isDark: menuTheme !== "light"
    readonly property color bgColor: isDark ? "#bd303034" : "#bdfafafc"
    readonly property color inkColor: isDark ? "#ffffff" : "#000000"
    readonly property color dangerColor: isDark ? "#ff453a" : "#ff3b30"
    readonly property color sepColor: isDark ? "#2bffffff" : "#383c3c43"
    readonly property color gapColor: isDark ? "#22000000" : "#1f3c3c43"
    readonly property color borderColor: isDark ? "#24ffffff" : "#243c3c43"
    readonly property color hoverColor: isDark ? "#24ffffff" : "#18282d32"
    readonly property color shadeColor: isDark ? "#47000000" : "#0f000000"

    // Layout & target geometry
    property real menuX: 0
    property real menuY: 0
    property real targetMenuHeight: 156
    property real originX: 0
    property real originY: 0
    property bool isAbove: false
    property string alignMode: "end"

    // Solarium 2-blob surface geometry (pad covers both trigger and panel)
    property real surfX: 0
    property real surfY: 0
    property real surfW: 240
    property real surfH: 220

    // Live Solarium morph outputs (in root coordinates)
    property real livePlatterX: 0
    property real livePlatterY: 0
    property real livePlatterW: 200
    property real livePlatterH: 156
    property real livePlatterR: 32
    property real liveAuxX: 0
    property real liveAuxY: 0
    property real liveAuxW: 0
    property real liveAuxH: 0
    property real liveAuxR: 0
    property real liveUnionWeight: 0
    property real liveSmoothPx: 0
    property real liveContentAlpha: 0
    property real liveContentScale: 1.0
    property real liveContentBlur: 0
    property real liveLens: 0
    property real liveLensExtent: 0
    property real liveContentOffsetX: 0
    property real liveContentOffsetY: 0
    property bool solariumTransitioning: false

    // Internal morph state + active morph source button
    property var morphState: null
    property var morphGeo: null
    property Item activeMorphSource: null
    property real activeMorphSourceBaseOpacity: 1.0

    // Non-LiquidGlass animation state
    property real animScale: 1.0
    property real animMenuOpacity: 0.0
    property real animItemsOpacity: 0.0
    property real animShadeOpacity: 0.0
    property real animElapsed: 0.0
    property bool animSettled: false
    property real closeStartScale: 1.0
    property real closeStartOpacity: 1.0
    property real closeStartShade: 1.0

    visible: menuState !== "closed"
    anchors.fill: parent

    function restoreMorphSource() {
        if (activeMorphSource) {
            if (activeMorphSource.morphAlpha !== undefined)
                activeMorphSource.morphAlpha = activeMorphSourceBaseOpacity
            else
                activeMorphSource.opacity = activeMorphSourceBaseOpacity
            activeMorphSource = null
        }
    }

    onMenuStateChanged: {
        if (menuState === "closed")
            restoreMorphSource()
    }

    function applySolariumVisual() {
        if (!morphState || !morphGeo) return
        const v = popover ? Popover.sample(morphState) : MenuMorph.sampleVisual(morphState, morphGeo, alignMode, isAbove)
        livePopGlass = popover ? v.glass : 1
        livePopBody = popover ? v.body : 1
        liveHaze = popover ? v.haze : 0
        livePlatterX = v.platterX
        livePlatterY = v.platterY
        livePlatterW = v.platterW
        livePlatterH = v.platterH
        livePlatterR = v.platterR
        liveAuxX = v.auxX
        liveAuxY = v.auxY
        liveAuxW = v.auxW
        liveAuxH = v.auxH
        liveAuxR = v.auxR
        liveUnionWeight = v.unionWeight
        liveSmoothPx = v.smoothPx
        liveContentAlpha = v.contentAlpha
        liveContentScale = v.contentScale
        liveContentBlur = v.contentBlur
        liveLens = v.lens
        liveLensExtent = v.lensExtent
        liveContentOffsetX = v.contentOffsetX
        liveContentOffsetY = v.contentOffsetY
        animMenuOpacity = 1.0
        animShadeOpacity = v.progress

        if (activeMorphSource) {
            const nextAlpha = activeMorphSourceBaseOpacity * v.glyph
            if (activeMorphSource.morphAlpha !== undefined)
                activeMorphSource.morphAlpha = nextAlpha
            else
                activeMorphSource.opacity = nextAlpha
        }
    }

    function computeMenuHeight() {
        let h = (liquidGlass ? 24 : 0) + headerHeight
        const list = items || []
        for (let i = 0; i < list.length; ++i) {
            h += list[i].separator ? (liquidGlass ? 12 : 7) : rowHeight
            if (liquidGlass && i > 0) h += 2
        }
        return Math.max(44, h)
    }

    function applyOptions(options) {
        header = options && options.header || null
        headerHeight = options && options.headerHeight || 0
        rowHeight = options && options.rowHeight || 44
        wideWidth = options && options.width || 0
        minFrost = options && options.frost || 0
        popover = Boolean(options && options.popover)
    }

    // options: { header, headerHeight, rowHeight, width, frost, popover }
    function openAt(triggerItem, menuItems, preferredPlacement, morphSourceItem, options) {
        if (!triggerItem) return
        applyOptions(options)
        swapFade.stop()
        swapAlpha = 1
        restoreMorphSource()
        selectDelayTimer.stop()
        pendingCallback = null
        activeIndex = -1
        if (menuItems !== undefined)
            items = menuItems
        if (preferredPlacement !== undefined && preferredPlacement.length > 0)
            placement = preferredPlacement
        if (liquidGlass) {
            const src = morphSourceItem || triggerItem
            activeMorphSource = src
            activeMorphSourceBaseOpacity = src.morphAlpha !== undefined ? src.morphAlpha : src.opacity
        }

        const tl = triggerItem.mapToItem(root, 0, 0)
        const tr = triggerItem.mapToItem(root, triggerItem.width, triggerItem.height)
        anchorRect = Qt.rect(tl.x, tl.y, tr.x - tl.x, tr.y - tl.y)
        placeAtAnchor()

        animElapsed = 0.0
        animSettled = false
        menuGlass.resetPress()
        if (liquidGlass) {
            morphState = popover ? Popover.open(morphGeo) : MenuMorph.init(morphGeo, null, true)
            solariumTransitioning = true
            applySolariumVisual()
        } else {
            animScale = startScale
            animMenuOpacity = 0.0
            animItemsOpacity = 0.0
            animShadeOpacity = 0.0
        }
        menuState = "open"
        menuGlass.syncSourceRect()
        console.log("[menu] open placement=" + placement + " liquidGlass=" + liquidGlass + " trigger=" + Math.round(anchorRect.x) + "," + Math.round(anchorRect.y) + " " + Math.round(anchorRect.width) + "x" + Math.round(anchorRect.height) + " -> menu=" + Math.round(menuX) + "," + Math.round(menuY) + " " + Math.round(menuWidth) + "x" + Math.round(targetMenuHeight))
    }

    // Other rows in the open menu, which grows or shrinks to fit them. With options it turns
    // into another menu; without, it keeps its header and width.
    function replaceItems(menuItems, options) {
        if (menuState !== "open") return
        const from = Qt.rect(menuX, menuY, menuWidth, targetMenuHeight)
        if (options !== undefined) {
            applyOptions(options)
            activeIndex = -1
            swapFade.restart()
        }
        items = menuItems
        placeAtAnchor(options === undefined)
        if (from.x === menuX && from.y === menuY && from.width === menuWidth && from.height === targetMenuHeight)
            return
        if (!liquidGlass || !morphState) return
        if (popover) {
            const live = Qt.rect(livePlatterX, livePlatterY, livePlatterW, livePlatterH)
            morphState = Popover.resize(options === undefined ? morphState : Popover.shown(live, livePlatterR), morphGeo)
            restoreMorphSource()
            startTransition()
            return
        }
        const s = morphState
        const move = function (spring, target) { Springs.retargetAnalyticalSpring(spring, target, 0.35, 0.86) }
        s.menuR = Math.min(menuRadius, Math.min(menuWidth, targetMenuHeight) * 0.5)
        move(s.platterCX, menuX + menuWidth * 0.5)
        move(s.platterCY, menuY + targetMenuHeight * 0.5)
        move(s.platterW, menuWidth)
        move(s.platterH, targetMenuHeight)
        if (s.released) move(s.platterR, s.menuR)
        startTransition()
    }

    function startTransition() {
        animElapsed = 0.0
        animSettled = false
        solariumTransitioning = true
        applySolariumVisual()
        menuGlass.syncSourceRect()
    }

    // Works out where the menu goes for its current rows.
    function placeAtAnchor(keepSide) {
        const tL = anchorRect.x
        const tT = anchorRect.y
        const tR = tL + anchorRect.width
        const tB = tT + anchorRect.height
        const tW = Math.max(16, tR - tL)
        const tH = Math.max(16, tB - tT)

        const w = menuWidth
        const h = computeMenuHeight()
        targetMenuHeight = h
        const bw = root.width
        const bh = root.height

        const parts = placement.split("-")
        const vert = parts[0] || "bottom"
        const align = parts[1] || "end"
        alignMode = align

        let above = vert === "top"
        const gap = popover ? 10 : root.gap
        const fitsBelow = tB + gap + h <= bh - edge
        const fitsAbove = tT - gap - h >= edge
        if (!above && !fitsBelow && fitsAbove) above = true
        else if (above && !fitsAbove && fitsBelow) above = false
        if (keepSide) above = isAbove
        isAbove = above

        const left = Springs.clamp(align === "start" ? tL : align === "center" ? (tL + tR - w) * 0.5 : (tR - w), edge, Math.max(edge, bw - w - edge))
        const top = liquidGlass && !popover
            ? Springs.clamp(above ? (tB - h) : tT, edge, Math.max(edge, bh - h - edge))
            : Springs.clamp(above ? (tT - gap - h) : (tB + gap), edge, Math.max(edge, bh - h - edge))

        menuX = left
        menuY = top
        originX = Springs.clamp((tL + tR) * 0.5 - left, 0, w)
        originY = (tT + tB) * 0.5 - top

        const fromObj = { left: tL, top: tT, width: tW, height: tH, radius: Math.min(tW, tH) * 0.5 }
        const toObj = { left: left, top: top, width: w, height: h, radius: menuRadius }
        const spare = popover ? 40 : 0
        const padX = spare + Math.max(24, (toObj.left - fromObj.left) + 12, (fromObj.left + fromObj.width) - (toObj.left + toObj.width) + 12)
        const padY = spare + Math.max(40, (toObj.top - fromObj.top) + 12, (fromObj.top + fromObj.height) - (toObj.top + toObj.height) + 12)
        surfX = toObj.left - padX
        surfY = toObj.top - padY
        surfW = Math.ceil(toObj.width + padX * 2)
        surfH = Math.ceil(toObj.height + padY * 2)
        morphGeo = { from: fromObj, to: toObj }
    }

    function close() {
        if (menuState !== "open") return
        console.log("[menu] close liquidGlass=" + liquidGlass)
        selectDelayTimer.stop()
        menuGlass.endPress()
        animElapsed = 0.0
        animSettled = false
        activeIndex = -1
        if (liquidGlass) {
            if (popover) Popover.close(morphState)
            else morphState = MenuMorph.init(morphGeo, morphState, false)
            solariumTransitioning = true
            applySolariumVisual()
        } else {
            closeStartScale = animScale
            closeStartOpacity = animMenuOpacity
            closeStartShade = animShadeOpacity
        }
        menuState = "closing"
    }

    function itemIndexAtRootPos(rx, ry) {
        if (menuState !== "open") return -1
        const lx = rx - menuX
        const ly = ry - menuY
        if (lx < 0 || lx > menuWidth || ly < 0 || ly > targetMenuHeight)
            return -1
        let cy = rowsTop
        const list = items || []
        for (let i = 0; i < list.length; ++i) {
            const ih = list[i].separator ? (liquidGlass ? 12 : 7) : rowHeight
            if (ly >= cy && ly < cy + ih)
                return (!list[i].separator && !list[i].disabled) ? i : -1
            cy += ih + (liquidGlass ? 2 : 0)
        }
        return -1
    }

    function beginDragAtRootPos(rx, ry) {
        if (liquidGlass && menuState === "open")
            menuGlass.beginPress(rx, ry, rx - menuX, ry - menuY)
    }

    function highlightAtRootPos(rx, ry) {
        activeIndex = itemIndexAtRootPos(rx, ry)
        if (liquidGlass && menuState === "open")
            menuGlass.updatePress(rx, ry, rx - menuX, ry - menuY)
    }

    function cancelDrag() {
        if (liquidGlass)
            menuGlass.endPress()
    }

    function moveSelection(direction) {
        const start = activeIndex < 0 && direction < 0 ? items.length : activeIndex
        for (let i = start + direction; i >= 0 && i < items.length; i += direction) {
            if (!items[i].separator && !items[i].disabled) {
                activeIndex = i
                return
            }
        }
    }

    function navigate(key, accept) {
        if (selectDelayTimer.running)
            return
        if (key === Qt.Key_Up || key === Qt.Key_Down)
            moveSelection(key === Qt.Key_Up ? -1 : 1)
        else if (key === Qt.Key_Left)
            close()
        else if (accept || key === Qt.Key_Right) {
            if (activeIndex < 0)
                moveSelection(1)
            else
                selectIndex(activeIndex)
        }
    }

    function selectIndex(idx) {
        const list = items || []
        if (menuState !== "open" || idx < 0 || idx >= list.length)
            return
        const entry = list[idx]
        if (!entry || entry.separator || entry.disabled)
            return
        console.log("[menu] select idx=" + idx + " label=" + (entry.label || ""))
        if (entry.stay) {
            // Turns this menu into the next one instead of closing it.
            entry.onSelect()
            return
        }
        activeIndex = idx
        pendingCallback = entry.onSelect || null
        selectDelayTimer.restart()
    }

    function finishDragAtRootPos(rx, ry) {
        if (liquidGlass)
            menuGlass.endPress()
        const idx = itemIndexAtRootPos(rx, ry)
        if (idx >= 0)
            selectIndex(idx)
        else
            close()
    }

    onWidthChanged: if (menuState === "open") close()
    onHeightChanged: if (menuState === "open") close()

    Timer {
        id: selectDelayTimer
        interval: root.liquidGlass ? 60 : 90
        onTriggered: {
            const cb = root.pendingCallback
            root.pendingCallback = null
            root.close()
            if (typeof cb === "function")
                cb()
        }
    }

    FrameAnimation {
        running: (root.menuState === "open" && !root.animSettled) || root.menuState === "closing"
        onTriggered: {
            const dt = Math.min(frameTime, 0.05)
            root.animElapsed += dt

            if (root.liquidGlass) {
                const done = root.popover ? Popover.step(root.morphState, dt) : MenuMorph.step(root.morphState, root.morphGeo, dt)
                root.applySolariumVisual()
                menuGlass.syncSourceRect()
                if (done || root.animElapsed > 1.5) {
                    console.log("[menu] solarium morph finished state=" + root.menuState + " elapsedMs=" + Math.round(root.animElapsed * 1000))
                    root.solariumTransitioning = false
                    if (root.menuState === "closing") {
                        root.menuState = "closed"
                    } else {
                        root.livePlatterX = root.menuX
                        root.livePlatterY = root.menuY
                        root.livePlatterW = root.menuWidth
                        root.livePlatterH = root.targetMenuHeight
                        root.livePlatterR = Math.min(root.menuRadius, Math.min(root.menuWidth, root.targetMenuHeight) * 0.5)
                        root.liveHaze = root.popover ? 1 : 0
                        root.livePopGlass = 1
                        root.livePopBody = 1
                        root.liveUnionWeight = 0
                        root.liveSmoothPx = 0
                        root.liveContentAlpha = 1.0
                        root.liveContentScale = 1.0
                        root.liveContentBlur = 0.0
                        root.liveLens = 0.0
                        root.liveContentOffsetX = 0.0
                        root.liveContentOffsetY = 0.0
                        root.animSettled = true
                    }
                }
                return
            }

            if (root.menuState === "open") {
                const s = Springs.evalStandardSpring(root.animElapsed, root.springResponse, root.springDamping)
                root.animScale = root.startScale + (1.0 - root.startScale) * s
                root.animMenuOpacity = Springs.clamp(root.animElapsed / 0.12, 0.0, 1.0)
                root.animShadeOpacity = Springs.clamp(root.animElapsed / 0.22, 0.0, 1.0)
                root.animItemsOpacity = Springs.clamp((root.animElapsed - 0.06) / 0.18, 0.0, 1.0)
                if (root.animElapsed >= 0.72 && Math.abs(1.0 - s) < 0.001) {
                    root.animScale = 1.0
                    root.animMenuOpacity = 1.0
                    root.animShadeOpacity = 1.0
                    root.animItemsOpacity = 1.0
                    root.animSettled = true
                }
            } else if (root.menuState === "closing") {
                const p = Springs.clamp(root.animElapsed / 0.20, 0.0, 1.0)
                const e = Springs.evalCloseEase(p)
                root.animScale = root.closeStartScale + (0.6 - root.closeStartScale) * e
                root.animMenuOpacity = root.closeStartOpacity * (1.0 - e)
                root.animShadeOpacity = root.closeStartShade * (1.0 - e)
                root.animItemsOpacity = root.animMenuOpacity
                if (p >= 1.0)
                    root.menuState = "closed"
            }
        }
    }

    // Full-window dim shade (transparent in Solarium Liquid Glass mode)
    Rectangle {
        anchors.fill: parent
        color: root.liquidGlass ? "transparent" : root.shadeColor
        opacity: root.animShadeOpacity

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: root.close()
        }
    }

    // Fixed-geometry menu host (zero layout reflow during Solarium 2-blob morph)
    // The page right around a popover goes out of focus.
    Item {
        id: haze
        readonly property real margin: 52
        x: root.menuX - margin
        y: root.menuY - margin
        width: root.menuWidth + margin * 2
        height: root.targetMenuHeight + margin * 2
        visible: root.liquidGlass && root.popover && root.liveHaze > 0.01 && root.backdropSource !== null
        layer.enabled: visible
        layer.effect: ShaderEffect {
            property vector2d size: Qt.vector2d(haze.width, haze.height)
            property real margin: haze.margin
            property real radius: root.menuRadius
            property real full: 20
            opacity: Math.min(1, root.liveHaze * 5)
            fragmentShader: "qrc:/shaders/soft_region.frag.qsb"
        }
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: haze.visible ? root.backdropSource : null
            sourceRect: Qt.rect(haze.x, haze.y, haze.width, haze.height)
            live: haze.visible
            smooth: true
            layer.enabled: haze.visible
            layer.effect: MultiEffect {
                blurEnabled: true
                blurMax: 16
                blur: root.liveHaze
                autoPaddingEnabled: false
            }
        }
    }

    Item {
        id: menuCard
        x: root.menuX
        y: root.menuY
        width: root.menuWidth
        height: root.liquidGlass ? root.targetMenuHeight : itemColumn.implicitHeight
        opacity: root.animMenuOpacity

        readonly property real liveRadius: root.liquidGlass
            ? root.livePlatterR
            : Math.min(width * 0.5, height * 0.5, root.menuRadius / Math.max(0.3, root.animScale))

        transform: [
            Scale {
                origin.x: root.liquidGlass ? menuCard.width * 0.5 : root.originX
                origin.y: root.liquidGlass ? menuCard.height * 0.5 : root.originY
                xScale: root.liquidGlass ? menuGlass.hostScaleX : root.animScale
                yScale: root.liquidGlass ? menuGlass.hostScaleY : root.animScale
            },
            Translate {
                x: root.liquidGlass ? menuGlass.hostTx : 0.0
                y: root.liquidGlass ? menuGlass.hostTy : 0.0
            }
        ]

        // Drop shadow (follows live platter bounds in Solarium mode)
        SoftShadow {
            x: root.liquidGlass ? (root.livePlatterX - root.menuX) : 0
            y: root.liquidGlass ? (root.livePlatterY - root.menuY) : 0
            width: root.liquidGlass ? root.livePlatterW : parent.width
            height: root.liquidGlass ? root.livePlatterH : parent.height
            offsetY: root.liquidGlass ? 12 : 10
            radius: menuCard.liveRadius
            blur: root.liquidGlass ? 34 : 44
            spread: 0
            color: root.liquidGlass ? (root.isDark ? "#59000000" : "#26000000") : "#26000000"
            opacity: root.liquidGlass ? root.liveContentAlpha : 1.0
        }

        // Solarium 2-blob Liquid Glass surface covering both trigger + panel
        LiquidGlassView {
            id: menuGlass
            x: root.surfX - root.menuX
            y: root.surfY - root.menuY
            width: root.surfW
            height: root.surfH
            visible: root.liquidGlass && root.backdropSource !== null
            backdropSource: root.backdropSource
            material: "regular"
            glassAppearance: Math.max(appSettings.glassAppearance, root.minFrost)
            dark: root.isDark
            useCustomShapes: true
            primaryOffset: Qt.vector2d(root.livePlatterX - root.surfX, root.livePlatterY - root.surfY)
            primarySize: Qt.vector2d(root.livePlatterW, root.livePlatterH)
            cornerRadius: root.livePlatterR
            auxOffset: Qt.vector2d(root.liveAuxX - root.surfX, root.liveAuxY - root.surfY)
            auxSize: Qt.vector2d(root.liveAuxW, root.liveAuxH)
            auxRadius: root.liveAuxR
            auxOpacity: root.liveUnionWeight
            smoothK: root.liveSmoothPx
            body: root.livePopBody
            glassOpacity: root.popover ? root.livePopGlass : Math.max(root.liveContentAlpha, root.liveUnionWeight)
            capturePad: 24
            menuTouchPhysics: true
            menuAnchorY: Springs.clamp(root.originY / Math.max(1, root.targetMenuHeight), 0.0, 1.0)
            touchBoundsOffset: Qt.vector2d(root.menuX - root.surfX, root.menuY - root.surfY)
            touchBoundsSize: Qt.vector2d(root.menuWidth, root.targetMenuHeight)
            fixedTextureWidth: root.surfW + 48
            fixedTextureHeight: root.surfH + 48
            liveCapture: root.visible
        }

        // Rounded clip mask for non-LiquidGlass frosted backdrop + menu items
        SmoothRect {
            id: cardMask
            anchors.fill: parent
            radius: menuCard.liveRadius
            color: "white"
            antialiasing: true
            visible: false
            layer.enabled: true
            layer.smooth: true
        }

        // Content container (fixed-size lens host in Solarium, masked card in non-LiquidGlass)
        Item {
            id: surfaceClip
            x: root.liquidGlass ? (root.surfX - root.menuX) : 0
            y: root.liquidGlass ? (root.surfY - root.menuY) : 0
            width: root.liquidGlass ? root.surfW : menuCard.width
            height: root.liquidGlass ? root.surfH : menuCard.height
            clip: false
            layer.enabled: !root.liquidGlass
            layer.smooth: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: cardMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            // Non-LiquidGlass overscanned frosted blur
            ShaderEffectSource {
                id: backdropSample
                readonly property real pad: 48
                x: -pad
                y: -pad
                width: menuCard.width + pad * 2
                height: menuCard.height + pad * 2
                visible: !root.liquidGlass && root.backdropSource !== null
                sourceItem: root.backdropSource
                sourceRect: Qt.rect(
                    root.menuX - pad,
                    root.menuY - pad,
                    menuCard.width + pad * 2,
                    menuCard.height + pad * 2)
                live: visible && root.visible
                smooth: true
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 64
                    saturation: 0.9
                    autoPaddingEnabled: false
                }
            }

            Rectangle {
                anchors.fill: parent
                visible: !root.liquidGlass
                color: root.bgColor
            }

            // Fixed-size lens layer covering the morph surface so scaled menu rows
            // are refracted and squircle-masked in live platter coordinates with
            // zero per-frame FBO reallocation.
            Item {
                id: lensHost
                anchors.fill: parent
                readonly property bool lensActive: root.liquidGlass
                    && (root.solariumTransitioning
                        || root.liveLens > 0.001
                        || root.liveContentBlur > 0.03
                        || Math.abs(root.liveContentScale - 1.0) > 0.001)
                layer.enabled: lensActive
                layer.smooth: true
                layer.effect: ShaderEffect {
                    fragmentShader: "qrc:/shaders/menu_lens.frag.qsb"
                    property vector2d itemSize: Qt.vector2d(lensHost.width, lensHost.height)
                    property vector4d platterRect: Qt.vector4d(
                        root.livePlatterX - root.surfX,
                        root.livePlatterY - root.surfY,
                        root.livePlatterW,
                        root.livePlatterH)
                    property real platterRadius: root.livePlatterR
                    property real lens: root.liveLens
                    property real blurPx: root.liveContentBlur
                    property real lensExtent: root.liveLensExtent
                }

                Column {
                    id: itemColumn
                    x: root.liquidGlass ? (root.menuX - root.surfX + root.liveContentOffsetX) : 0
                    y: root.liquidGlass ? (root.menuY - root.surfY + root.liveContentOffsetY) : 0
                    width: root.menuWidth
                    topPadding: root.liquidGlass ? 12 : 0
                    bottomPadding: root.liquidGlass ? 12 : 0
                    spacing: root.liquidGlass ? 2 : 0
                    opacity: (root.liquidGlass ? root.liveContentAlpha : root.animItemsOpacity) * root.swapAlpha

                    transform: Scale {
                        origin.x: itemColumn.width * 0.5
                        origin.y: itemColumn.height * 0.5
                        xScale: root.liquidGlass ? root.liveContentScale : 1.0
                        yScale: root.liquidGlass ? root.liveContentScale : 1.0
                    }

                Loader {
                    width: itemColumn.width
                    // The column also puts its spacing after this one.
                    height: root.headerHeight - itemColumn.spacing
                    active: root.header !== null
                    visible: active
                    sourceComponent: root.header
                }

                Repeater {
                    model: root.items

                    delegate: Item {
                        id: rowItem
                        required property var modelData
                        required property int index

                        readonly property bool isSep: Boolean(modelData.separator)
                        readonly property bool isDestructive: Boolean(modelData.destructive)
                        readonly property bool isDisabled: Boolean(modelData.disabled)
                        readonly property bool isChecked: Boolean(modelData.checked)
                        readonly property color ink: isDestructive ? root.dangerColor
                            : isChecked ? (root.isDark ? "#121214" : "#ffffff") : root.inkColor
                        readonly property bool prevIsSep: index > 0 && Boolean(root.items[index - 1].separator)
                        readonly property bool highlighted: !isSep && !isDisabled
                            && (root.activeIndex === index || rowMouse.containsMouse)

                        width: itemColumn.width
                        height: isSep ? (root.liquidGlass ? 12 : 7) : root.rowHeight
                        opacity: isDisabled ? 0.35 : 1.0

                        Rectangle {
                            visible: rowItem.isSep && !root.liquidGlass
                            anchors.fill: parent
                            color: root.gapColor
                        }
                        Rectangle {
                            visible: rowItem.isSep && root.liquidGlass
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 28
                            anchors.rightMargin: 28
                            height: 1
                            color: root.sepColor
                        }

                        Rectangle {
                            visible: !root.liquidGlass && !rowItem.isSep && rowItem.index > 0 && !rowItem.prevIsSep
                            anchors.top: parent.top
                            anchors.left: parent.left
                            anchors.right: parent.right
                            height: 0.5
                            color: root.sepColor
                        }

                        SmoothRect {
                            visible: !rowItem.isSep
                            anchors.fill: parent
                            anchors.leftMargin: root.liquidGlass ? 12 : 0
                            anchors.rightMargin: root.liquidGlass ? 12 : 0
                            radius: root.liquidGlass ? height * 0.5 : 0
                            // A checked row stands out, like the chosen one in the system's own pickers.
                            color: rowItem.isChecked ? (root.isDark ? "#e8ffffff" : "#d9000000")
                                : rowItem.highlighted ? root.hoverColor : "transparent"
                            border.width: (root.liquidGlass && rowItem.highlighted) ? 0.5 : 0
                            border.pixelAligned: false
                            border.color: "#33ffffff"
                            Behavior on color { ColorAnimation { duration: 120 } }
                        }

                        Row {
                            visible: !rowItem.isSep
                            anchors.fill: parent
                            anchors.leftMargin: root.liquidGlass ? 26 : 16
                            anchors.rightMargin: root.liquidGlass ? 26 : 16
                            spacing: 12

                            // A picture before the text: an app's own icon, or a symbol.
                            Item {
                                id: rowPicture
                                visible: Boolean(rowItem.modelData.image || rowItem.modelData.symbol)
                                width: 30
                                height: 30
                                anchors.verticalCenter: parent.verticalCenter
                                Image {
                                    id: appIcon
                                    anchors.fill: parent
                                    source: rowItem.modelData.image || ""
                                    sourceSize: Qt.size(90, 90)
                                    smooth: true
                                    mipmap: true
                                    visible: status === Image.Ready
                                }
                                Image {
                                    anchors.centerIn: parent
                                    width: 20
                                    height: 20
                                    source: rowItem.modelData.symbol || ""
                                    sourceSize: Qt.size(60, 60)
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    visible: !appIcon.visible
                                    layer.enabled: visible
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        brightness: 1.0
                                        colorization: 1.0
                                        colorizationColor: rowItem.ink
                                    }
                                }
                            }

                            Column {
                                width: parent.width - (rowIcon.visible ? (rowIcon.width + 12) : 0)
                                    - (rowPicture.visible ? (rowPicture.width + 12) : 0)
                                    - (checkMark.visible ? (checkMark.width + 12) : 0)
                                    - (rowBars.visible ? (rowBars.width + 12) : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1
                                Text {
                                    width: parent.width
                                    text: rowItem.modelData.label || ""
                                    color: rowItem.ink
                                    font.family: root.theme.fontFamily
                                    font.pixelSize: root.liquidGlass ? 15 : 16
                                    font.weight: root.liquidGlass ? Font.Medium : Font.Normal
                                    font.letterSpacing: root.liquidGlass ? -0.18 : -0.41
                                    elide: Text.ElideRight
                                }
                                FadedText {
                                    width: parent.width
                                    visible: text.length > 0
                                    text: rowItem.modelData.detail || ""
                                    color: rowItem.ink
                                    opacity: 0.6
                                    font.family: root.theme.fontFamily
                                    font.pixelSize: 12
                                    elide: Text.ElideRight
                                }
                            }

                            PlayingBars {
                                id: rowBars
                                visible: Boolean(rowItem.modelData.playing)
                                playing: visible
                                anchors.verticalCenter: parent.verticalCenter
                                height: 12
                                barWidth: 1.6
                                spacing: 1.6
                                color: rowItem.ink
                                opacity: 0.6
                            }

                            Shape {
                                id: checkMark
                                visible: rowItem.isChecked
                                width: 14
                                height: 12
                                anchors.verticalCenter: parent.verticalCenter
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: rowItem.ink
                                    strokeWidth: 2
                                    fillColor: "transparent"
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    startX: 1.5; startY: 6.5
                                    PathLine { x: 5.2; y: 10.3 }
                                    PathLine { x: 12.5; y: 1.6 }
                                }
                            }

                            Image {
                                id: rowIcon
                                visible: Boolean(rowItem.modelData.icon)
                                width: 18
                                height: 18
                                anchors.verticalCenter: parent.verticalCenter
                                source: rowItem.modelData.icon || ""
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                layer.enabled: visible
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: rowItem.isDestructive ? root.dangerColor : root.inkColor
                                }
                            }
                        }

                        MouseArea {
                            preventStealing: true   // keep drags on the glass, not the lyrics scroller
                            id: rowMouse
                            visible: !rowItem.isSep && !rowItem.isDisabled
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.ArrowCursor
                            onPressed: function (ev) {
                                root.activeIndex = rowItem.index
                                if (!root.liquidGlass) return
                                const gp = mapToItem(root, ev.x, ev.y)
                                menuGlass.beginPress(gp.x, gp.y, gp.x - root.menuX, gp.y - root.menuY)
                            }
                            onPositionChanged: function (ev) {
                                if (!pressed) return
                                const gp = mapToItem(root, ev.x, ev.y)
                                root.activeIndex = root.itemIndexAtRootPos(gp.x, gp.y)
                                if (root.liquidGlass)
                                    menuGlass.updatePress(gp.x, gp.y, gp.x - root.menuX, gp.y - root.menuY)
                            }
                            onReleased: function (ev) {
                                const gp = mapToItem(root, ev.x, ev.y)
                                if (root.liquidGlass) menuGlass.endPress()
                                const idx = root.itemIndexAtRootPos(gp.x, gp.y)
                                if (idx >= 0)
                                    root.selectIndex(idx)
                                else
                                    root.activeIndex = -1
                            }
                            onCanceled: {
                                if (root.liquidGlass) menuGlass.endPress()
                                root.activeIndex = -1
                            }
                        }
                    }
                }
                }
            }
        }

        // Crisp 0.5px outer hairline (non-LiquidGlass only)
        SmoothRect {
            anchors.fill: parent
            visible: !root.liquidGlass
            radius: menuCard.liveRadius
            color: "transparent"
            border.width: 0.5
            border.pixelAligned: false
            border.color: root.borderColor
            antialiasing: true
        }
    }
}
