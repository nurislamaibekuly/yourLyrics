pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../solarium"

// Dual-mode port of src/renderer/ui/alertview.{js,css} (iOS UIAlertController)
// and src/renderer/solarium/alertview.{js,css} (Liquid Glass capsule alert).
Item {
    id: root

    required property var theme
    property Item backdropSource: null
    property string alertTheme: "dark" // "dark" | "light"
    property bool liquidGlass: true

    readonly property bool isDark: alertTheme !== "light"
    readonly property bool isOpen: alertState === "open"
    property string alertState: "closed" // "closed" | "open" | "closing"

    property string alertTitle: ""
    property string alertMessage: ""
    property var actions: []
    property bool remoteFocusVisible: false
    property int selectedAction: 0

    function navigate(key, accept) {
        if (!isOpen)
            return
        if (accept) {
            triggerAction(actions[selectedAction])
            return
        }
        const previous = isStacked ? Qt.Key_Up : Qt.Key_Left
        const next = isStacked ? Qt.Key_Down : Qt.Key_Right
        if (key === previous || key === next)
            selectedAction = Math.max(0, Math.min(actions.length - 1, selectedAction + (key === previous ? -1 : 1)))
    }

    // Palette tokens matching ui/alertview.css & solarium/alertview.css
    readonly property color stdBgColor: isDark ? "#c72c2c2e" : "#d1fafafa"
    readonly property color inkColor: isDark ? "#ffffff" : "#000000"
    readonly property color ink2Color: liquidGlass
        ? (isDark ? "#b8ebebf5" : "#b83c3c43")
        : (isDark ? "#99ebebf5" : "#993c3c43")
    readonly property color tintColor: isDark ? "#0a84ff" : "#007aff"
    readonly property color dangerColor: liquidGlass
        ? (isDark ? "#ff453a" : "#ff3b30")
        : "#ff3b30"
    readonly property color separatorColor: isDark ? "#a6545458" : "#4a3c3c43"
    readonly property color stdHighlightColor: isDark ? "#0fffffff" : "#0e000000"
    readonly property color pillBgColor: isDark ? "#57787880" : "#29787880"
    readonly property color pillHoverColor: isDark ? "#6b787880" : "#38787880"
    readonly property color ringColor: isDark ? "#24ffffff" : "#8cffffff"

    readonly property real cardWidth: Math.min(
        liquidGlass ? 300 : 270,
        Math.max(220, width - (liquidGlass ? 36 : 40))
    )
    readonly property real cardRadius: liquidGlass ? 34 : 14
    readonly property bool isStacked: actions.length > 2

    anchors.fill: parent
    visible: alertState !== "closed"

    function normalizeActions(raw) {
        let list = (raw && raw.length > 0)
            ? raw.map(function (a) {
                return typeof a === "string"
                    ? { text: a, style: "default" }
                    : Object.assign({ style: "default" }, a)
            })
            : [{ text: "OK", style: "default" }]

        // Auto-assign prominent capsule fill in Liquid Glass mode (matching solarium/alertview.js)
        let hasExplicit = false
        for (let i = 0; i < list.length; ++i) {
            if (typeof list[i].prominent === "boolean") {
                hasExplicit = true
                break
            }
        }
        if (!hasExplicit) {
            if (list.length === 1) {
                list[0].prominent = list[0].style !== "cancel"
            } else if (list.length === 2) {
                let primaryIdx = -1
                for (let i = 0; i < list.length; ++i) {
                    if (list[i].style !== "cancel") { primaryIdx = i; break }
                }
                if (primaryIdx === -1) primaryIdx = 1
                for (let i = 0; i < list.length; ++i) {
                    list[i].prominent = (i === primaryIdx && list[i].style !== "cancel")
                }
            } else {
                for (let i = 0; i < list.length; ++i) {
                    list[i].prominent = (i === 0 && list[i].style === "default")
                }
            }
        }
        return list
    }

    function open(opts) {
        const o = opts || {}
        closeAnim.stop()
        openAnim.stop()
        alertTitle = o.title || ""
        alertMessage = o.message || ""
        actions = normalizeActions(o.actions)
        selectedAction = Math.max(0, actions.findIndex(action => action.style === "cancel"))
        alertState = "open"
        dimLayer.opacity = 0.0
        cardWrap.opacity = 0.0
        cardWrap.animScale = 1.185
        openAnim.restart()
        if (root.liquidGlass)
            cardGlass.syncSourceRect()
    }

    function confirm(title, message, opts) {
        const o = opts || {}
        const confirmText = o.confirmText || "OK"
        const cancelText = o.cancelText || "Cancel"
        const destructive = Boolean(o.destructive)
        open({
            title: title,
            message: message,
            actions: [
                {
                    text: cancelText,
                    style: "cancel",
                    onTrigger: o.onCancel || null
                },
                {
                    text: confirmText,
                    style: destructive ? "destructive" : "default",
                    prominent: true,
                    onTrigger: o.onConfirm || null
                }
            ]
        })
    }

    function triggerAction(action) {
        if (alertState !== "open") return
        const cb = action && typeof action.onTrigger === "function" ? action.onTrigger : null
        dismiss()
        if (cb) cb()
    }

    function cancel() {
        if (alertState !== "open") return
        for (let i = 0; i < actions.length; ++i) {
            if (actions[i].style === "cancel") {
                triggerAction(actions[i])
                return
            }
        }
        dismiss()
    }

    function dismiss() {
        if (alertState !== "open") return
        alertState = "closing"
        openAnim.stop()
        closeAnim.restart()
    }

    // Spring-like iOS enter transition (1.185 -> 1.0, opacity 0 -> 1, cubic-bezier(0.32, 0.72, 0, 1))
    ParallelAnimation {
        id: openAnim
        NumberAnimation {
            target: dimLayer
            property: "opacity"
            to: 0.4
            duration: root.liquidGlass ? 480 : 400
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        }
        NumberAnimation {
            target: cardWrap
            property: "opacity"
            to: 1.0
            duration: root.liquidGlass ? 480 : 400
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        }
        NumberAnimation {
            target: cardWrap
            property: "animScale"
            to: 1.0
            duration: root.liquidGlass ? 480 : 400
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        }
    }

    // iOS exit fades out in place without reversing scale
    ParallelAnimation {
        id: closeAnim
        NumberAnimation {
            target: dimLayer
            property: "opacity"
            to: 0.0
            duration: root.liquidGlass ? 420 : 320
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        }
        NumberAnimation {
            target: cardWrap
            property: "opacity"
            to: 0.0
            duration: root.liquidGlass ? 420 : 320
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        }
        onFinished: {
            if (root.alertState === "closing")
                root.alertState = "closed"
        }
    }

    // Modal backdrop dimmer (blocks all clicks behind the alert)
    Rectangle {
        id: dimLayer
        anchors.fill: parent
        color: "#000000"
        opacity: 0.0

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            onWheel: function (wheel) { wheel.accepted = true }
        }
    }

    // Centered alert card
    Item {
        id: cardWrap
        anchors.centerIn: parent
        width: root.cardWidth
        height: contentCol.implicitHeight
        property real animScale: 1.0
        opacity: 0.0

        transform: [
            Scale {
                origin.x: cardWrap.width * 0.5
                origin.y: cardWrap.height * 0.5
                xScale: cardWrap.animScale * (root.liquidGlass ? cardGlass.hostScaleX : 1.0)
                yScale: cardWrap.animScale * (root.liquidGlass ? cardGlass.hostScaleY : 1.0)
            },
            Translate {
                x: root.liquidGlass ? cardGlass.hostTx : 0.0
                y: root.liquidGlass ? cardGlass.hostTy : 0.0
            }
        ]

        // Elevation shadow
        SoftShadow {
            anchors.fill: parent
            offsetY: root.liquidGlass ? (root.isDark ? 24 : 22) : 12
            radius: root.cardRadius
            blur: root.liquidGlass ? (root.isDark ? 60 : 54) : 40
            spread: 0
            color: root.liquidGlass
                ? (root.isDark ? "#73000000" : "#47000000")
                : "#38000000"
        }

        // Liquid Glass surface (Solarium alert)
        LiquidGlassView {
            id: cardGlass
            anchors.fill: parent
            visible: root.liquidGlass
            backdropSource: root.backdropSource
            material: "alert"
            dark: root.isDark
            cornerRadius: root.cardRadius
            capturePad: 24
            pressScaleAmount: 0.04
            pressTranslateAmount: 7.0
            fixedTextureWidth: root.cardWidth + 48
            fixedTextureHeight: Math.max(120, cardWrap.height) + 48
            liveCapture: root.visible
        }

        // Interactive press-and-drag stretch across the entire Liquid Glass alert card
        MouseArea {
            preventStealing: true   // keep drags on the glass, not the lyrics scroller
            anchors.fill: parent
            enabled: root.liquidGlass && root.alertState === "open"
            acceptedButtons: Qt.LeftButton
            onPressed: function (ev) {
                const p = mapToItem(root, ev.x, ev.y)
                cardGlass.beginPress(p.x, p.y, ev.x, ev.y)
            }
            onPositionChanged: function (ev) {
                if (!pressed) return
                const p = mapToItem(root, ev.x, ev.y)
                cardGlass.updatePress(p.x, p.y, ev.x, ev.y)
            }
            onReleased: cardGlass.endPress()
            onCanceled: cardGlass.endPress()
        }

        // Non-LiquidGlass frosted card surface (iOS UIAlertController)
        Item {
            id: stdCardBg
            anchors.fill: parent
            visible: !root.liquidGlass

            SmoothRect {
                id: stdMask
                anchors.fill: parent
                radius: root.cardRadius
                color: "white"
                antialiasing: true
                visible: false
                layer.enabled: true
                layer.smooth: true
            }

            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: stdMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                // Live blurred backdrop slice behind the frosted card
                ShaderEffectSource {
                    id: stdBlurSrc
                    readonly property real pad: 24
                    x: -pad
                    y: -pad
                    width: parent.width + pad * 2
                    height: parent.height + pad * 2
                    visible: root.backdropSource !== null
                    sourceItem: root.backdropSource
                    property real gx: 0
                    property real gy: 0
                    sourceRect: Qt.rect(gx - pad, gy - pad, width, height)
                    live: root.visible && !root.liquidGlass
                    smooth: true
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        blurEnabled: true
                        blurMax: 48
                        blur: 0.82
                        saturation: 0.55
                        autoPaddingEnabled: false
                    }
                    function sync() {
                        if (!root.backdropSource) return
                        const p = cardWrap.mapToItem(root.backdropSource, 0, 0)
                        if (isFinite(p.x) && isFinite(p.y)) {
                            gx = p.x
                            gy = p.y
                        }
                    }
                    Connections {
                        target: root
                        function onVisibleChanged() { if (root.visible) stdBlurSrc.sync() }
                        function onWidthChanged() { stdBlurSrc.sync() }
                        function onHeightChanged() { stdBlurSrc.sync() }
                    }
                    Component.onCompleted: sync()
                }

                Rectangle {
                    anchors.fill: parent
                    color: root.stdBgColor
                }
            }
        }

        // Alert text + actions content
        Column {
            id: contentCol
            width: parent.width

            // Text block
            Column {
                width: parent.width
                topPadding: root.liquidGlass ? 24 : 19
                bottomPadding: root.liquidGlass ? 0 : 15
                leftPadding: root.liquidGlass ? 24 : 16
                rightPadding: root.liquidGlass ? 24 : 16
                spacing: root.liquidGlass ? 8 : 3

                Text {
                    visible: root.alertTitle.length > 0
                    width: parent.width - parent.leftPadding - parent.rightPadding
                    text: root.alertTitle
                    color: root.inkColor
                    font.family: root.theme.fontFamily
                    font.pixelSize: 17
                    font.weight: root.liquidGlass ? Font.DemiBold : Font.Medium
                    font.letterSpacing: root.liquidGlass ? -0.34 : -0.4
                    horizontalAlignment: root.liquidGlass ? Text.AlignLeft : Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }

                Text {
                    visible: root.alertMessage.length > 0
                    width: parent.width - parent.leftPadding - parent.rightPadding
                    text: root.alertMessage
                    color: root.ink2Color
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.liquidGlass ? 15 : 13
                    font.weight: Font.Normal
                    font.letterSpacing: root.liquidGlass ? -0.15 : 0
                    lineHeight: root.liquidGlass ? 20 : 18
                    lineHeightMode: Text.FixedHeight
                    horizontalAlignment: root.liquidGlass ? Text.AlignLeft : Text.AlignHCenter
                    wrapMode: Text.WordWrap
                }
            }

            // =================================================================
            // LIQUID GLASS ACTIONS (capsule pills, 10px gap, 46px height)
            // =================================================================
            Item {
                visible: root.liquidGlass
                width: parent.width
                implicitHeight: visible ? (lgGrid.implicitHeight + 19 + 14) : 0

                Grid {
                    id: lgGrid
                    x: 14
                    y: 19
                    width: parent.width - 28
                    columns: root.isStacked ? 1 : Math.max(1, root.actions.length)
                    spacing: 10

                    Repeater {
                        model: root.liquidGlass ? root.actions : []

                        Item {
                            id: lgBtn
                            required property var modelData
                            required property int index

                            readonly property string style: modelData.style || "default"
                            readonly property bool prominent: Boolean(modelData.prominent)
                            readonly property bool destructive: style === "destructive"

                            width: root.isStacked
                                ? lgGrid.width
                                : (lgGrid.width - (Math.max(1, root.actions.length) - 1) * 10) / Math.max(1, root.actions.length)
                            height: 46

                            Rectangle {
                                anchors.fill: parent
                                radius: 23
                                antialiasing: true
                                color: lgBtn.prominent
                                    ? (lgBtn.destructive ? root.dangerColor : root.tintColor)
                                    : (lgMouse.containsMouse || lgMouse.pressed
                                        ? root.pillHoverColor
                                        : root.pillBgColor)
                                opacity: lgMouse.pressed ? 0.86 : 1.0
                                Behavior on opacity { NumberAnimation { duration: 90 } }
                            }

                            Text {
                                anchors.centerIn: parent
                                width: parent.width - 24
                                text: lgBtn.modelData.text || ""
                                color: lgBtn.prominent
                                    ? "#ffffff"
                                    : (lgBtn.destructive
                                        ? root.dangerColor
                                        : (lgBtn.style === "default" ? root.tintColor : root.inkColor))
                                font.family: root.theme.fontFamily
                                font.pixelSize: 16
                                font.weight: lgBtn.prominent ? Font.DemiBold : Font.Medium
                                font.letterSpacing: -0.16
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            SmoothRect {
                                anchors.fill: parent
                                anchors.margins: 2
                                visible: root.remoteFocusVisible && root.selectedAction === lgBtn.index
                                color: "transparent"
                                border.color: root.inkColor
                                border.width: 2
                                radius: 22
                            }

                            MouseArea {
                                preventStealing: true   // keep drags on the glass, not the lyrics scroller
                                id: lgMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                property real pressX: 0
                                property real pressY: 0
                                property bool dragged: false
                                onPressed: function (ev) {
                                    const p = mapToItem(root, ev.x, ev.y)
                                    const lp = mapToItem(cardWrap, ev.x, ev.y)
                                    pressX = p.x
                                    pressY = p.y
                                    dragged = false
                                    cardGlass.beginPress(p.x, p.y, lp.x, lp.y)
                                }
                                onPositionChanged: function (ev) {
                                    if (!pressed) return
                                    const p = mapToItem(root, ev.x, ev.y)
                                    const lp = mapToItem(cardWrap, ev.x, ev.y)
                                    if (Math.hypot(p.x - pressX, p.y - pressY) > 10)
                                        dragged = true
                                    cardGlass.updatePress(p.x, p.y, lp.x, lp.y)
                                }
                                onReleased: function (ev) {
                                    cardGlass.endPress()
                                    if (!dragged && ev.x >= 0 && ev.x <= width && ev.y >= 0 && ev.y <= height)
                                        root.triggerAction(lgBtn.modelData)
                                }
                                onCanceled: cardGlass.endPress()
                            }
                        }
                    }
                }
            }

            // =================================================================
            // NON-LIQUID GLASS ACTIONS (iOS UIAlertController hairline dividers)
            // =================================================================
            Item {
                visible: !root.liquidGlass
                width: parent.width
                implicitHeight: visible ? (stdGrid.implicitHeight + 0.5) : 0

                // Top hairline separator
                Rectangle {
                    width: parent.width
                    height: 0.5
                    color: root.separatorColor
                }

                Grid {
                    id: stdGrid
                    y: 0.5
                    width: parent.width
                    columns: root.isStacked ? 1 : Math.max(1, root.actions.length)

                    Repeater {
                        model: !root.liquidGlass ? root.actions : []

                        Item {
                            id: stdBtn
                            required property var modelData
                            required property int index

                            readonly property string style: modelData.style || "default"
                            readonly property bool destructive: style === "destructive"
                            readonly property bool isCancel: style === "cancel"
                            readonly property bool isLast: index === root.actions.length - 1
                            readonly property bool isFirst: index === 0

                            width: root.isStacked
                                ? stdGrid.width
                                : stdGrid.width / Math.max(1, root.actions.length)
                            height: 44

                            // Pressed highlight clipped to bottom corners when applicable
                            SmoothRect {
                                anchors.fill: parent
                                bottomLeftRadius: (!root.isStacked && stdBtn.isFirst) || (root.isStacked && stdBtn.isLast) ? root.cardRadius : 0
                                bottomRightRadius: (!root.isStacked && stdBtn.isLast) || (root.isStacked && stdBtn.isLast) ? root.cardRadius : 0
                                color: stdMouse.pressed ? root.stdHighlightColor : "transparent"
                            }

                            // Vertical divider between side-by-side buttons
                            Rectangle {
                                visible: !root.isStacked && stdBtn.index > 0
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                width: 0.5
                                color: root.separatorColor
                            }

                            // Horizontal divider between stacked buttons
                            Rectangle {
                                visible: root.isStacked && stdBtn.index > 0
                                anchors.top: parent.top
                                anchors.left: parent.left
                                anchors.right: parent.right
                                height: 0.5
                                color: root.separatorColor
                            }

                            Text {
                                anchors.centerIn: parent
                                width: parent.width - 16
                                text: stdBtn.modelData.text || ""
                                color: stdBtn.destructive ? root.dangerColor : root.tintColor
                                font.family: root.theme.fontFamily
                                font.pixelSize: 17
                                font.weight: stdBtn.isCancel ? Font.DemiBold : Font.Normal
                                horizontalAlignment: Text.AlignHCenter
                                elide: Text.ElideRight
                            }

                            SmoothRect {
                                anchors.fill: parent
                                anchors.margins: 2
                                visible: root.remoteFocusVisible && root.selectedAction === stdBtn.index
                                color: "transparent"
                                border.color: root.inkColor
                                border.width: 2
                                radius: 10
                            }

                            MouseArea {
                                id: stdMouse
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.triggerAction(stdBtn.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
