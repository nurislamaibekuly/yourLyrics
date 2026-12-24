pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../solarium"

// Port of src/renderer/ui/sheetview.js + src/renderer/ui/sheetview.css:
// iOS 18-style non-LiquidGlass modal sheet with spring-driven presentation
// (response 0.5, damping 0.9), velocity-aware drag-to-dismiss with upward
// rubber-banding, modern 38px-radius titled header + close button, and a
// continuous `progress` (0..1) property for scaling/dimming the page behind.
Item {
    id: root

    required property var theme
    property string title: ""
    property string sheetTheme: "dark" // "dark" | "light"
    property bool liquidGlass: true
    property bool grabber: false
    property bool fitContent: false
    property bool scrollable: true
    property bool subScrollLocked: false
    property real topInset: 90
    property real maxWidth: 420
    property real sheetRadius: title.length > 0 ? 38 : 12
    property bool dismissOnTap: false
    property bool interactiveDismiss: true
    property Component fullScreenContent
    readonly property bool fullScreen: fullScreenContent !== null
    readonly property Item fullScreenItem: fullScreenLoader.item
    readonly property real fullScreenOpacity: fullScreen ? fullScreenLoader.opacity : 0
    property real springResponse: 0.5
    property real springDamping: 0.9
    property real presentDelay: 0        // seconds the sheet waits before it starts to rise
    property real presentWait: 0
    property alias headerOpacity: headerBar.opacity

    // Optional way to close (response in seconds, 0 = off): the sheet starts slowly and speeds
    // up as it drops, and the page behind brightens on its own, quicker spring. Opening and
    // dragging always use the ordinary spring.
    property real glideResponse: 0
    property real glideDimResponse: 0.3
    property bool gliding: false
    property real glide: 0
    property real glideDim: 0
    property real glideVel: 0
    property real glideDimVel: 0

    readonly property bool isOpen: sheetState === "open"
    property string sheetState: "closed" // "closed" | "open" | "closing"
    readonly property real progress: fullScreen ? 0 : gliding ? glideDim : clamp(1.0 - sheetY / Math.max(1.0, sheetHeight), 0.0, 1.0)

    // Exposed palette tokens matching .sheetview--standard in sheetview.css
    readonly property bool isDark: sheetTheme !== "light"
    readonly property color bgColor: isDark ? "#1c1c1e" : "#f2f2f7"
    readonly property color inkColor: isDark ? "#ffffff" : "#000000"
    readonly property color groupBgColor: isDark ? "#2c2c2e" : "#ffffff"
    readonly property color separatorColor: isDark ? "#7a545458" : "#1f3c3c43"
    readonly property color accentColor: isDark ? "#0a84ff" : "#007aff"
    readonly property color closeBgColor: isDark ? "#26787880" : "#1f787880"
    readonly property color closeHoverColor: isDark ? "#40787880" : "#33787880"
    readonly property color grabberColor: isDark ? "#4debebf5" : "#4d3c3c43"
    readonly property color shadowColor: isDark ? "#6b000000" : "#29000000"

    default property alias contentData: contentHost.data
    property alias overlayData: overlayHost.data
    // Behind the main list, reaching the sheet's top edge. It stays put when the list
    // scrolls, since moving it up would show it above the sheet.
    property alias backgroundData: backgroundHost.data
    readonly property real scrollOffset: scrollView.contentY

    // iOS-style pushed sub-page: the main list slides out to the left (and
    // dims) while the sub-page slides in from the right, driven by a
    // critically damped spring like UINavigationController's push/pop.
    property alias subPageData: subPageHost.data
    property string subPageTitle: ""
    property bool showingSubPage: false
    property real pageProgress: 0
    property real pageVel: 0
    property bool pageSpringRunning: false
    readonly property real pageResponse: 0.3

    onShowingSubPageChanged: {
        if (!visible) {
            pageSpringRunning = false
            pageProgress = showingSubPage ? 1 : 0
            pageVel = 0
            return
        }
        pageSpringRunning = true
    }

    FrameAnimation {
        running: root.pageSpringRunning
        onTriggered: {
            let dt = Math.min(frameTime, 0.05)
            const w = (2.0 * Math.PI) / root.pageResponse
            const to = root.showingSubPage ? 1 : 0
            let x = root.pageProgress
            let v = root.pageVel
            while (dt > 0.0) {
                const h = Math.min(dt, 1.0 / 240.0)
                v += (-w * w * (x - to) - 2.0 * w * v) * h
                x += v * h
                dt -= h
            }
            if (Math.abs(x - to) < 0.0005 && Math.abs(v) < 0.01) {
                root.pageProgress = to
                root.pageVel = 0
                root.pageSpringRunning = false
            } else {
                root.pageProgress = x
                root.pageVel = v
            }
        }
    }

    function pushSubPage(pageTitle) {
        subPageTitle = pageTitle
        subScrollView.contentY = 0
        showingSubPage = true
    }

    function popSubPage() {
        showingSubPage = false
    }

    readonly property real viewportHeight: Math.max(0, sheetHeight - overshootPad - (headerBar.visible ? 8 : (grabberBar.visible ? 18 : 0)) - (headerBar.visible ? 64 : 8))
    readonly property real sheetCardX: sheetCard.x
    readonly property real sheetCardY: sheetCard.y
    readonly property real contentTopOffset: scrollView.anchors.topMargin + contentHost.topPadding

    signal presented()
    signal dismissed()

    // Physics state (px offset from resting open position; 0 = open, sheetHeight = closed)
    readonly property real overshootPad: 80
    readonly property real sheetWidth: Math.min(width, maxWidth > 0 ? maxWidth : width)
    readonly property real maxSheetHeight: Math.max(200, height - topInset + overshootPad)
    readonly property real fittedHeight: contentHost.implicitHeight + 24 + overshootPad
    readonly property real sheetHeight: fitContent
        ? Math.min(maxSheetHeight, Math.max(200, fittedHeight))
        : maxSheetHeight
    readonly property real restingTopY: Math.max(topInset, height - (sheetHeight - overshootPad))

    property real sheetY: sheetHeight
    property real springVel: 0.0
    property real springTarget: 0.0
    property real activeResponse: springResponse
    property real activeDamping: springDamping
    property bool springRunning: false
    property bool dragging: false

    visible: sheetState !== "closed"
    anchors.fill: parent

    function clamp(v, lo, hi) {
        return Math.min(Math.max(v, lo), hi)
    }

    function revealRow(row) {
        const host = showingSubPage ? subPageHost : contentHost
        const view = showingSubPage ? subScrollView : scrollView
        const y = row.mapToItem(host, 0, 0).y
        // The bottom overshootPad of the sheet is below the window.
        const low = Math.max(0, y + row.height - (view.height - overshootPad) + 24)
        view.cancelFlick()
        view.contentY = clamp(view.contentY, low, Math.max(low, y - host.topPadding))
    }

    function present() {
        if (sheetState === "open") return
        console.log("[sheet] present title=" + title + " height=" + Math.round(sheetHeight))
        if (sheetState === "closed") {
            sheetY = sheetHeight
            springVel = 0.0
            scrollView.contentY = 0
        }
        sheetState = "open"
        startSpring(0.0, springVel, springResponse, springDamping)
        presentWait = presentDelay
    }

    function dismiss(v0) {
        if (sheetState !== "open") return
        const initV = (v0 !== undefined && isFinite(v0)) ? v0 : 0.0
        console.log("[sheet] dismiss title=" + title + " v0=" + Math.round(initV))
        sheetState = "closing"
        if (glideResponse > 0 && sheetY === 0 && !springRunning) {
            glide = 1
            glideDim = 1
            glideVel = 0
            glideDimVel = 0
            gliding = true
            springRunning = true
        } else {
            startSpring(sheetHeight, initV, 0.4, 1.0)
        }
    }

    // Critically damped spring, solved exactly, so the frame rate does not change its path.
    function criticalStep(x, v, to, response, dt) {
        const w = (2.0 * Math.PI) / response
        const d = x - to
        const b = v + w * d
        const e = Math.exp(-w * dt)
        return [to + (d + b * dt) * e, (b - w * (d + b * dt)) * e]
    }

    function stepGlide(frame) {
        const dt = Math.min(frame, 0.05)
        const g = criticalStep(glide, glideVel, 0, glideResponse, dt)
        const d = criticalStep(glideDim, glideDimVel, 0, glideDimResponse, dt)
        glide = g[0]
        glideVel = g[1]
        glideDim = clamp(d[0], 0, 1)
        glideDimVel = d[1]
        if (glide > 0.005) {
            sheetY = sheetHeight * Math.pow(1.0 - glide, 3)
            return
        }
        glide = 0
        sheetY = sheetHeight
        springVel = 0
        gliding = false
        settle()
    }

    function settle() {
        springRunning = false
        console.log("[sheet] settled title=" + title + " state=" + sheetState)
        if (sheetState === "closing") {
            sheetState = "closed"
            showingSubPage = false
            dismissed()
        } else if (sheetState === "open") {
            presented()
        }
    }

    onDraggingChanged: if (dragging) gliding = false

    function startSpring(target, v0, response, damping) {
        springTarget = target
        springVel = v0
        activeResponse = Math.max(0.05, response)
        activeDamping = damping
        gliding = false
        presentWait = 0
        springRunning = true
    }

    onHeightChanged: {
        if (sheetState === "closed")
            sheetY = sheetHeight
    }
    onSheetHeightChanged: {
        if (sheetState === "closed") sheetY = sheetHeight
        else if (sheetState === "closing") springTarget = sheetHeight
        // The spring destination must follow a resize during dismissal.
        if (scrollView)
            scrollView.contentY = clamp(scrollView.contentY, 0,
                Math.max(0, scrollView.contentHeight - scrollView.height))
    }

    // Sub-stepped damped harmonic oscillator matching sheetview.js _animate()
    FrameAnimation {
        running: root.springRunning
        onTriggered: {
            if (root.gliding) {
                root.stepGlide(frameTime)
                return
            }
            let dt = Math.min(frameTime, 0.05)
            if (root.presentWait > 0) {
                // Building the sheet can make this a long frame, so count it as a short one.
                const left = root.presentWait - Math.min(dt, 1.0 / 60.0)
                root.presentWait = Math.max(0, left)
                if (left > 0) return
                dt = -left
            }
            const w = (2.0 * Math.PI) / root.activeResponse
            const k = w * w
            const c = 2.0 * root.activeDamping * w
            let x = root.sheetY
            let v = root.springVel
            const to = root.springTarget

            while (dt > 0.0) {
                const h = Math.min(dt, 1.0 / 240.0)
                v += (-k * (x - to) - c * v) * h
                x += v * h
                dt -= h
            }

            if (Math.abs(x - to) < 0.3 && Math.abs(v) < 10.0) {
                root.sheetY = to
                root.springVel = 0.0
                root.settle()
            } else {
                root.sheetY = x
                root.springVel = v
            }
        }
    }

    // Outside hit catcher (blocks clicks to page behind; optionally dismisses on tap)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        onPressed: {
            if (root.dismissOnTap && root.interactiveDismiss)
                root.dismiss(0)
        }
    }

    // Sheet surface container
    Item {
        id: sheetCard
        visible: !root.fullScreen
        x: Math.round((root.width - root.sheetWidth) * 0.5)
        y: root.restingTopY + root.sheetY
        width: root.sheetWidth
        height: root.sheetHeight

        // Soft elevation shadow (matching 0 8px 32px rgba(0,0,0,.42/.16))
        SoftShadow {
            anchors.fill: parent
            offsetY: 8
            radius: root.sheetRadius
            blur: 32
            spread: 0
            color: root.shadowColor
        }

        // Solid rounded sheet body (top corners rounded, bottom flat)
        Rectangle {
            id: cardBg
            anchors.fill: parent
            topLeftRadius: root.sheetRadius
            topRightRadius: root.sheetRadius
            bottomLeftRadius: 0
            bottomRightRadius: 0
            color: root.bgColor
            antialiasing: true

            // Swallow background clicks inside the sheet so they never fall through
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
            }

            // Keep a readable header on renderers that cannot run the blur.
            Rectangle {
                visible: headerBlur.overlap > 0 && headerBar.visible && root.scrollable && !headerBlur.supported
                opacity: headerBlur.overlap
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: headerBlur.height
                topLeftRadius: root.sheetRadius
                topRightRadius: root.sheetRadius
                bottomLeftRadius: 0
                bottomRightRadius: 0
                antialiasing: true
                z: 3
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.bgColor }
                    GradientStop { position: 0.5; color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.72) }
                    GradientStop { position: 1.0; color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.0) }
                }
            }

            // Standard titled header (height 64px, centered title, 42x42 close button)
            Item {
                id: headerBar
                visible: root.title.length > 0
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: visible ? 64 : 0
                z: 4

                // Drag-to-dismiss handle across the header bar
                MouseArea {
                    anchors.fill: parent
                    cursorShape: root.dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
                    property real startGlobalY: 0
                    property real baseSheetY: 0
                    property bool dragActive: false
                    property var samples: []

                    onPressed: function (ev) {
                        if (!root.interactiveDismiss || root.sheetState !== "open") return
                        const p = mapToItem(root, ev.x, ev.y)
                        startGlobalY = p.y
                        baseSheetY = root.sheetY
                        dragActive = false
                        samples = [[Date.now(), p.y]]
                    }

                    onPositionChanged: function (ev) {
                        if (!pressed || !root.interactiveDismiss || root.sheetState !== "open") return
                        const p = mapToItem(root, ev.x, ev.y)
                        if (!dragActive) {
                            if (p.y - startGlobalY <= 6) return
                            dragActive = true
                            root.dragging = true
                            root.springRunning = false
                            startGlobalY = p.y
                            baseSheetY = root.sheetY
                        }
                        const raw = baseSheetY + (p.y - startGlobalY)
                        root.sheetY = raw < 0 ? raw / 6.0 : raw
                        const now = Date.now()
                        samples.push([now, p.y])
                        while (samples.length > 2 && now - samples[0][0] > 120)
                            samples.shift()
                    }

                    onReleased: {
                        if (!dragActive) return
                        dragActive = false
                        root.dragging = false
                        const s0 = samples[0]
                        const s1 = samples[samples.length - 1]
                        const dt = (s1[0] - s0[0]) / 1000.0
                        const v = dt > 0 ? (s1[1] - s0[1]) / dt : 0.0
                        const shouldClose = v > 700.0 || (root.sheetY > root.sheetHeight * 0.3 && v > -300.0)
                        if (shouldClose)
                            root.dismiss(Math.max(v, 0.0))
                        else
                            root.startSpring(0.0, v, root.springResponse, root.springDamping)
                    }

                    onCanceled: {
                        if (!dragActive) return
                        dragActive = false
                        root.dragging = false
                        root.startSpring(0.0, 0.0, root.springResponse, root.springDamping)
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 20
                    width: parent.width - 136
                    visible: opacity > 0
                    opacity: 1 - root.pageProgress
                    text: root.title
                    color: root.inkColor
                    font.family: root.theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.Medium
                    font.letterSpacing: -0.34
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 20
                    width: parent.width - 136
                    visible: root.pageProgress > 0
                    opacity: root.pageProgress
                    text: root.subPageTitle
                    color: root.inkColor
                    font.family: root.theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.Medium
                    font.letterSpacing: -0.34
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                }

                // 42x42 circular back button for a pushed sub-page (mirrors the close button)
                Item {
                    id: backBtn
                    width: 42
                    height: 42
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.topMargin: 12
                    anchors.leftMargin: 16
                    visible: root.pageProgress > 0
                    opacity: root.pageProgress
                    enabled: root.showingSubPage

                    transform: [
                        Scale {
                            origin.x: backBtn.width * 0.5
                            origin.y: backBtn.height * 0.5
                            xScale: root.liquidGlass ? backGlass.hostScaleX : (backMouse.pressed ? 0.94 : 1.0)
                            yScale: root.liquidGlass ? backGlass.hostScaleY : (backMouse.pressed ? 0.94 : 1.0)
                        },
                        Translate {
                            x: root.liquidGlass ? backGlass.hostTx : 0
                            y: root.liquidGlass ? backGlass.hostTy : 0
                        }
                    ]

                    LiquidGlassView {
                        id: backGlass
                        anchors.fill: parent
                        visible: root.liquidGlass
                        backdropSource: subPage
                        backdropColor: root.bgColor
                        material: "regular"
                        dark: root.isDark
                        cornerRadius: 21
                        capturePad: 16
                        pressScaleAmount: 0.10
                        pressTranslateAmount: 9.0
                        pressGrowPx: 6.0
                    }

                    Rectangle {
                        anchors.fill: parent
                        visible: !root.liquidGlass
                        radius: 21
                        color: backMouse.containsMouse ? root.closeHoverColor : root.closeBgColor
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    // Back chevron (SF Symbol: chevron.left)
                    Image {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: -0.5
                        width: 11
                        height: 18
                        source: "qrc:/shared/icons/sf-chevron-left.svg"
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: false
                        sourceSize.width: 34
                        sourceSize.height: 54
                        layer.enabled: !root.isDark
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            colorization: 1.0
                            colorizationColor: root.inkColor
                        }
                    }

                    MouseArea {
                        id: backMouse
                        anchors.fill: parent
                        preventStealing: true
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: function (ev) {
                            if (!root.liquidGlass) return
                            const g = mapToItem(headerBar, ev.x, ev.y)
                            backGlass.beginPress(g.x, g.y, ev.x, ev.y)
                        }
                        onPositionChanged: function (ev) {
                            if (!pressed || !root.liquidGlass) return
                            const g = mapToItem(headerBar, ev.x, ev.y)
                            backGlass.updatePress(g.x, g.y, ev.x, ev.y)
                        }
                        onReleased: if (root.liquidGlass) backGlass.endPress()
                        onCanceled: if (root.liquidGlass) backGlass.endPress()
                        onClicked: root.popSubPage()
                    }
                }

                // 42x42 circular close button (Solarium Liquid Glass or solid fallback)
                Item {
                    id: closeBtn
                    width: 42
                    height: 42
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 12
                    anchors.rightMargin: 16

                    transform: [
                        Scale {
                            origin.x: closeBtn.width * 0.5
                            origin.y: closeBtn.height * 0.5
                            xScale: root.liquidGlass ? closeGlass.hostScaleX : (closeMouse.pressed ? 0.94 : 1.0)
                            yScale: root.liquidGlass ? closeGlass.hostScaleY : (closeMouse.pressed ? 0.94 : 1.0)
                        },
                        Translate {
                            x: root.liquidGlass ? closeGlass.hostTx : 0
                            y: root.liquidGlass ? closeGlass.hostTy : 0
                        }
                    ]

                    LiquidGlassView {
                        id: closeGlass
                        anchors.fill: parent
                        visible: root.liquidGlass
                        backdropSource: pages
                        backdropColor: root.bgColor
                        material: "regular"
                        dark: root.isDark
                        cornerRadius: 21
                        capturePad: 16
                        pressScaleAmount: 0.10
                        pressTranslateAmount: 9.0
                        pressGrowPx: 6.0
                    }

                    Rectangle {
                        anchors.fill: parent
                        visible: !root.liquidGlass
                        radius: 21
                        color: closeMouse.containsMouse ? root.closeHoverColor : root.closeBgColor
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    // Close icon (SF Symbol: xmark)
                    Image {
                        anchors.centerIn: parent
                        width: 15
                        height: 15
                        source: "qrc:/shared/icons/sf-xmark.svg"
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: false
                        sourceSize.width: 46
                        sourceSize.height: 46
                        layer.enabled: !root.isDark
                        layer.smooth: true
                        layer.effect: MultiEffect {
                            colorization: 1.0
                            colorizationColor: root.inkColor
                        }
                    }

                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        preventStealing: true
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: function (ev) {
                            if (!root.liquidGlass) return
                            const g = mapToItem(headerBar, ev.x, ev.y)
                            closeGlass.beginPress(g.x, g.y, ev.x, ev.y)
                        }
                        onPositionChanged: function (ev) {
                            if (!pressed || !root.liquidGlass) return
                            const g = mapToItem(headerBar, ev.x, ev.y)
                            closeGlass.updatePress(g.x, g.y, ev.x, ev.y)
                        }
                        onReleased: if (root.liquidGlass) closeGlass.endPress()
                        onCanceled: if (root.liquidGlass) closeGlass.endPress()
                        onClicked: root.dismiss(0)
                    }
                }
            }

            // Optional grabber pill for untitled sheets
            Item {
                id: grabberBar
                visible: root.title.length === 0 && root.grabber
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: visible ? 18 : 0

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 5
                    width: 36
                    height: 5
                    radius: 3
                    color: root.grabberColor
                }
            }

            // Main list + pushed sub-page; also the source of the header blur
            Item {
                id: pages
                anchors.fill: parent

                Item {
                    anchors.fill: parent
                    // Not hidden with "visible", which would collapse the list's layout.
                    opacity: root.pageProgress > 0.9995 ? 0 : 1
                    // Sliding away, its cards would show outside the rounded top corners.
                    layer.enabled: root.pageProgress > 0.0005 && root.pageProgress <= 0.9995
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: subPageMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    Item {
                        id: backgroundHost
                        width: parent.width
                        height: parent.height
                        transform: Translate { x: -0.3 * scrollView.width * root.pageProgress }
                    }

                    // Scrollable content viewport that glides behind the header fade gradient
                    Flickable {
                        id: scrollView
                        anchors.top: parent.top
                        anchors.topMargin: headerBar.visible ? 8 : (grabberBar.visible ? 18 : 0)
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        clip: true
                        interactive: root.scrollable && !root.showingSubPage
                        enabled: !root.showingSubPage
                        contentWidth: width
                        contentHeight: root.scrollable ? (contentHost.implicitHeight + root.overshootPad + 24) : scrollView.height
                        boundsBehavior: Flickable.DragAndOvershootBounds
                        flickableDirection: Flickable.VerticalFlick
                        pressDelay: Qt.platform.os === "android" ? 80 : 0

                        Column {
                            id: contentHost
                            width: scrollView.width
                            topPadding: headerBar.visible ? 64 : 8
                            transform: Translate { x: -0.3 * scrollView.width * root.pageProgress }
                        }
                    }
                }

                // Sheet-shaped mask so the sliding sub-page keeps the rounded top corners
                Rectangle {
                    id: subPageMask
                    anchors.fill: parent
                    topLeftRadius: root.sheetRadius
                    topRightRadius: root.sheetRadius
                    color: "white"
                    antialiasing: true
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                }

                // Pushed sub-page, slides in from the right over the main list
                Item {
                    id: subPage
                    anchors.fill: parent
                    clip: true
                    visible: root.pageProgress > 0.0005
                    enabled: root.showingSubPage
                    layer.enabled: visible
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: subPageMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    // Dims the main list as it slides away
                    Rectangle {
                        anchors.fill: parent
                        color: "#000000"
                        opacity: (root.isDark ? 0.4 : 0.15) * root.pageProgress
                    }

                    Item {
                        width: parent.width
                        height: parent.height
                        transform: Translate { x: subPage.width * (1 - root.pageProgress) }

                        Rectangle {
                            anchors.fill: parent
                            color: root.bgColor
                        }

                        Flickable {
                            id: subScrollView
                            anchors.fill: parent
                            anchors.topMargin: scrollView.anchors.topMargin
                            clip: true
                            interactive: !root.subScrollLocked
                            contentWidth: width
                            contentHeight: subPageHost.implicitHeight + root.overshootPad + 24
                            boundsBehavior: Flickable.DragAndOvershootBounds
                            flickableDirection: Flickable.VerticalFlick
                            pressDelay: Qt.platform.os === "android" ? 80 : 0

                            Column {
                                id: subPageHost
                                width: subScrollView.width
                                topPadding: contentHost.topPadding
                            }
                        }
                    }
                }
            }

            // iOS-style progressive blur under the header: a blurred copy of the
            // content, strongest at the top edge, that hands over to the sharp
            // content below the title.
            Item {
                id: headerBlur
                readonly property real inset: scrollView.anchors.topMargin + contentHost.topPadding - headerBar.height
                // 0..1 as content scrolls the first 24px under the header.
                readonly property real overlap: root.clamp(
                    Math.max(0, scrollView.contentY - inset) * (1 - root.pageProgress)
                    + Math.max(0, subScrollView.contentY - inset) * root.pageProgress, 0, 24) / 24
                readonly property bool supported: GraphicsInfo.api !== GraphicsInfo.Software
                    && blurFinal.status !== ShaderEffect.Error
                visible: supported && headerBar.visible && root.scrollable && !root.fullScreen
                    && root.sheetState !== "closed" && overlap > 0
                opacity: overlap
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: headerBar.height + 40
                z: 3

                // Blurred levels run at half the real pixel density; the sharp
                // level is captured at full density so the bottom edge matches.
                readonly property real pxScale: Screen.devicePixelRatio * appSettings.uiScale
                readonly property real captureScale: Math.max(0.5, pxScale * 0.5)
                readonly property size texSize: Qt.size(Math.max(1, Math.ceil(width * captureScale)),
                                                        Math.max(1, Math.ceil(height * captureScale)))

                ShaderEffectSource {
                    id: headerBlurSource
                    anchors.fill: parent
                    sourceItem: pages
                    sourceRect: Qt.rect(0, 0, headerBlur.width, headerBlur.height)
                    textureSize: headerBlur.texSize
                    live: true
                    hideSource: false
                    smooth: true
                    visible: false
                }

                ShaderEffectSource {
                    id: headerSharpSource
                    anchors.fill: parent
                    sourceItem: pages
                    sourceRect: Qt.rect(0, 0, headerBlur.width, headerBlur.height)
                    textureSize: Qt.size(Math.max(1, Math.ceil(headerBlur.width * headerBlur.pxScale)),
                                         Math.max(1, Math.ceil(headerBlur.height * headerBlur.pxScale)))
                    live: true
                    hideSource: false
                    smooth: true
                    visible: false
                }

                // Level 1: 2.5px uniform Gaussian
                ShaderEffect {
                    id: blur1H
                    width: headerBlur.width; height: headerBlur.height
                    visible: false
                    property var source: headerBlurSource
                    property vector2d step: Qt.vector2d(1 / headerBlur.texSize.width, 0)
                    property real sigma: 2.5 * headerBlur.captureScale
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
                    // Must stay on: a layer toggled later leaves consumers
                    // bound to the un-layered item, which samples as empty.
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: headerBlur.texSize
                }
                ShaderEffect {
                    id: blur1
                    width: headerBlur.width; height: headerBlur.height
                    visible: false
                    property var source: blur1H
                    property vector2d step: Qt.vector2d(0, 1 / headerBlur.texSize.height)
                    property real sigma: blur1H.sigma
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: headerBlur.texSize
                }

                // Level 2: 6px uniform Gaussian
                ShaderEffect {
                    id: blur2H
                    width: headerBlur.width; height: headerBlur.height
                    visible: false
                    property var source: headerBlurSource
                    property vector2d step: Qt.vector2d(1 / headerBlur.texSize.width, 0)
                    property real sigma: 6 * headerBlur.captureScale
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
                    // Must stay on: a layer toggled later leaves consumers
                    // bound to the un-layered item, which samples as empty.
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: headerBlur.texSize
                }
                ShaderEffect {
                    id: blur2
                    width: headerBlur.width; height: headerBlur.height
                    visible: false
                    property var source: blur2H
                    property vector2d step: Qt.vector2d(0, 1 / headerBlur.texSize.height)
                    property real sigma: blur2H.sigma
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: headerBlur.texSize
                }

                // Level 3: 13px uniform Gaussian
                ShaderEffect {
                    id: blur3H
                    width: headerBlur.width; height: headerBlur.height
                    visible: false
                    property var source: headerBlurSource
                    property vector2d step: Qt.vector2d(1 / headerBlur.texSize.width, 0)
                    property real sigma: 13 * headerBlur.captureScale
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
                    // Must stay on: a layer toggled later leaves consumers
                    // bound to the un-layered item, which samples as empty.
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: headerBlur.texSize
                }
                ShaderEffect {
                    id: blur3
                    width: headerBlur.width; height: headerBlur.height
                    visible: false
                    property var source: blur3H
                    property vector2d step: Qt.vector2d(0, 1 / headerBlur.texSize.height)
                    property real sigma: blur3H.sigma
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur.frag.qsb"
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: headerBlur.texSize
                }

                // Blend the levels by height and composite over the sheet
                ShaderEffect {
                    id: blurFinal
                    anchors.fill: parent
                    property var level0: headerSharpSource
                    property var level1: blur1
                    property var level2: blur2
                    property var level3: blur3
                    property color bgColor: root.bgColor
                    property vector2d itemSize: Qt.vector2d(width, height)
                    property real tint: root.isDark ? 0.18 : 0.28
                    property real cornerRadius: root.sheetRadius
                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                    fragmentShader: "qrc:/shaders/header_blur_composite.frag.qsb"
                }
            }
        }
    }
    // Full-window overlay above sheetCard (used by ShareLyricsSheet's flying lyric pill)
    Item {
        id: overlayHost
        anchors.fill: parent
        z: 10
    }

    Loader {
        id: fullScreenLoader
        anchors.fill: parent
        active: root.fullScreen && root.visible
        sourceComponent: root.fullScreenContent
        opacity: root.clamp(1 - root.sheetY / Math.max(1, root.sheetHeight), 0, 1)
        enabled: root.isOpen
    }
}
