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

    readonly property bool isOpen: sheetState === "open"
    property string sheetState: "closed" // "closed" | "open" | "closing"
    readonly property real progress: fullScreen ? 0 : clamp(1.0 - sheetY / Math.max(1.0, sheetHeight), 0.0, 1.0)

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
        const y = row.mapToItem(contentHost, 0, 0).y
        const topInset = contentHost.topPadding
        scrollView.cancelFlick()
        scrollView.contentY = clamp(scrollView.contentY,
            Math.max(0, y + row.height - scrollView.height + 8),
            Math.max(0, y - topInset))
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
    }

    function dismiss(v0) {
        if (sheetState !== "open") return
        const initV = (v0 !== undefined && isFinite(v0)) ? v0 : 0.0
        console.log("[sheet] dismiss title=" + title + " v0=" + Math.round(initV))
        sheetState = "closing"
        startSpring(sheetHeight, initV, 0.4, 1.0)
    }

    function startSpring(target, v0, response, damping) {
        springTarget = target
        springVel = v0
        activeResponse = Math.max(0.05, response)
        activeDamping = damping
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
            let dt = Math.min(frameTime, 0.05)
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
                root.springRunning = false
                console.log("[sheet] settled title=" + root.title + " state=" + root.sheetState)
                if (root.sheetState === "closing") {
                    root.sheetState = "closed"
                    root.dismissed()
                } else if (root.sheetState === "open") {
                    root.presented()
                }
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

            // Top 92px fade gradient over scrolled content (matching sheetview.css)
            Rectangle {
                visible: headerBar.visible && root.scrollable
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 92
                topLeftRadius: root.sheetRadius
                topRightRadius: root.sheetRadius
                bottomLeftRadius: 0
                bottomRightRadius: 0
                antialiasing: true
                z: 3
                gradient: Gradient {
                    GradientStop { position: 0.0; color: root.bgColor }
                    GradientStop { position: 0.48; color: Qt.rgba(root.bgColor.r, root.bgColor.g, root.bgColor.b, 0.72) }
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
                    text: root.title
                    color: root.inkColor
                    font.family: root.theme.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.Medium
                    font.letterSpacing: -0.34
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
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
                    scale: closeMouse.pressed && root.liquidGlass ? 1.08 : 1.0
                    Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }

                    LiquidGlassView {
                        anchors.fill: parent
                        visible: root.liquidGlass
                        backdropSource: scrollView
                        backdropColor: root.bgColor
                        material: "regular"
                        dark: root.isDark
                        cornerRadius: 21
                        capturePad: 14
                        pressProgress: closeMouse.pressed ? 1.0 : 0.0
                        pressInflate: 0.05
                    }

                    Rectangle {
                        anchors.fill: parent
                        visible: !root.liquidGlass
                        radius: 21
                        color: closeMouse.containsMouse ? root.closeHoverColor : root.closeBgColor
                        Behavior on color { ColorAnimation { duration: 140 } }
                    }

                    // Crisp 18x18 X icon (stroke-width 2.8, rounded caps)
                    Canvas {
                        anchors.centerIn: parent
                        width: 18
                        height: 18
                        property color strokeColor: root.inkColor
                        onStrokeColorChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.strokeStyle = strokeColor
                            ctx.lineWidth = 2.1
                            ctx.lineCap = "round"
                            ctx.beginPath()
                            ctx.moveTo(4.9, 4.9)
                            ctx.lineTo(13.1, 13.1)
                            ctx.moveTo(13.1, 4.9)
                            ctx.lineTo(4.9, 13.1)
                            ctx.stroke()
                        }
                    }

                    MouseArea {
                        id: closeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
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

            // Scrollable content viewport that glides behind the header fade gradient
            Flickable {
                id: scrollView
                anchors.top: parent.top
                anchors.topMargin: headerBar.visible ? 8 : (grabberBar.visible ? 18 : 0)
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                clip: true
                interactive: root.scrollable
                contentWidth: width
                contentHeight: root.scrollable ? (contentHost.implicitHeight + root.overshootPad + 24) : scrollView.height
                boundsBehavior: Flickable.DragAndOvershootBounds
                flickableDirection: Flickable.VerticalFlick
                pressDelay: Qt.platform.os === "android" ? 80 : 0

                Column {
                    id: contentHost
                    width: scrollView.width
                    topPadding: headerBar.visible ? 64 : 8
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
