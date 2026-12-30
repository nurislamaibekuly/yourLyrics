pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "../solarium"

// First-launch setup, shown by HelloScreen after "Get Started". The live backdrop stays,
// dimmed, behind a miniature player (SetupPreview) that takes on every choice as it is
// made. The choices sit beside it, or under it in a narrow window.
// Steps: layout, look (light or dark, and the glass), lyrics, artwork, music app.
Item {
    id: root

    property Item backdropSource: null
    property var theme: null
    // mainWindow.resolvedFontFamily: font id -> family name.
    property var fontResolver: null
    // playerBackend, for the open music apps.
    property var player: null
    property string initialUiStyle: "macos"
    property string initialTheme: "dark"
    property bool initialLiquidGlass: true

    // Emitted on "Start Listening" with every chosen setting.
    signal setupDone(var settings)

    property int step: 0
    property string uiStyle: ["macos", "macos_old", "tvos", "ios", "ipados"].indexOf(initialUiStyle) >= 0 ? initialUiStyle : "macos"
    property string appearance: initialTheme === "light" ? "light" : "dark"
    property bool liquidGlass: initialLiquidGlass
    property real glassAppearance: appSettings.glassAppearance
    property string fontId: appSettings.fontFamily
    property int lyricsWeight: appSettings.lyricsWeight
    property bool lineBlur: appSettings.lineBlur
    // macOS 15 had no line blur, so its layout starts without. The switch still changes it.
    readonly property bool oldMacPicked: uiStyle === "macos_old"
    onOldMacPickedChanged: lineBlur = !oldMacPicked
    property bool lineScale: appSettings.lineScale
    property bool animatedCovers: appSettings.animatedCovers
    property bool bleedArtwork: appSettings.bleedArtwork
    property bool backdropPulse: appSettings.backdropPulse
    property bool changing: false
    property bool completedSetup: false
    // The switch the keys or the remote point at; -1 until they are used.
    property int keyRow: -1

    readonly property bool dark: appearance === "dark"
    property color veilColor: dark ? "#08080a" : "#f4f4f8"
    property color inkColor: dark ? "#ffffff" : "#000000"
    // The white is blended in, which makes it brighter than it reads here.
    property color secondaryInk: dark ? "#85ffffff" : "#a6000000"
    property color cardColor: dark ? "#1fffffff" : "#b8ffffff"
    property color chosenColor: dark ? "#3dffffff" : "#ffffff"
    // The cards' colour without transparency, for the switches' cut-outs.
    property color solidCardColor: dark ? "#3a3a3e" : "#ffffff"
    property color separatorColor: dark ? "#24ffffff" : "#1f000000"
    property color sliderTrackColor: dark ? "#47ffffff" : "#38787880"
    // Text and cards change together with the page behind them.
    component Tone: ColorAnimation { duration: 280; easing.type: Easing.InOutQuad }
    Behavior on veilColor { Tone {} }
    Behavior on inkColor { Tone {} }
    Behavior on secondaryInk { Tone {} }
    Behavior on cardColor { Tone {} }
    Behavior on chosenColor { Tone {} }
    Behavior on solidCardColor { Tone {} }
    Behavior on separatorColor { Tone {} }
    Behavior on sliderTrackColor { Tone {} }
    readonly property string fontFamily: theme ? theme.fontFamily : "SF Pro Display"

    // Side by side when there is room for both, else the preview goes on top.
    readonly property bool wide: width >= 720 && width > height * 1.1
    readonly property real sideMargin: wide ? Math.max(32, width * 0.045) : 20
    readonly property real panelWidth: wide ? Math.max(330, Math.min(420, width * 0.34)) : Math.min(480, width - 2 * sideMargin)
    // Larger on a TV or a big window, to be read from further away.
    readonly property real panelScale: wide ? Math.max(1, Math.min(1.7, width / 1300, height / 760)) : 1
    readonly property real panelX: wide ? width - sideMargin - panelWidth * panelScale : (width - panelWidth) / 2
    readonly property real topInset: (theme ? theme.titlebarHeight : 38) + 8

    // Android and Android TV have a fixed layout: no layout step.
    readonly property bool showStyleStep: Qt.platform.os !== "android" && !appSettings.isAndroidTv
    // Decided once: the steps mustn't change while they are being walked through.
    property bool showSourceStep: false
    Component.onCompleted: showSourceStep = Boolean(player && player.sourcesSupported)
    readonly property var stepIds: (showStyleStep ? ["style"] : []).concat(["look", "lyrics", "artwork"], showSourceStep ? ["source"] : [])
    readonly property string currentStep: stepIds[step]
    readonly property var stepInfo: ({
        style: { title: "Choose a layout", description: "You can change any of this later in Settings." },
        look: { title: "Light or dark?", description: "This is for menus, sheets and buttons." },
        lyrics: { title: "Style your lyrics", description: "Pick a font and how the lines move." },
        artwork: { title: "Set the scene", description: "Choose what the cover and the background do while you listen." },
        source: { title: "Where do you listen?", description: "Pick the music app to follow." }
    })
    readonly property bool canBleed: uiStyle === "macos" || uiStyle === "macos_old" || uiStyle === "ipados" || uiStyle === "tvos"

    readonly property var styleOptions: [
        { value: "macos", label: "macOS", detail: "Cover on the left, lyrics on the right", icon: "macos" },
        { value: "macos_old", label: "macOS (Old)", detail: "The full-screen player from macOS 15", icon: "macos" },
        { value: "ipados", label: "iPadOS", detail: "Like macOS, with a taller screen", icon: "ipados" },
        { value: "ios", label: "iOS", detail: "Tall, with the lyrics under the title", icon: "ios" },
        { value: "tvos", label: "tvOS", detail: "Big text for across the room", icon: "tvos" }
    ]

    readonly property var fontOptions: [
        { value: "sf-pro", label: "SF Pro" },
        { value: "system", label: "System" },
        { value: "rounded", label: "Rounded" },
        { value: "serif", label: "Serif" },
        { value: "mono", label: "Mono" }
    ]

    readonly property var weightOptions: [
        { value: 400, label: "Regular" },
        { value: 500, label: "Medium" },
        { value: 700, label: "Bold" },
        { value: 800, label: "Heavy" }
    ]

    // 32x32 stroke icons from setup-flow.js, as SVG path data.
    readonly property var icons: ({
        sun: { stroke: ["M10.4 16a5.6 5.6 0 1 0 11.2 0a5.6 5.6 0 1 0 -11.2 0Z", "M26.00 16.00L28.60 16.00M23.07 23.07L24.91 24.91M16.00 26.00L16.00 28.60M8.93 23.07L7.09 24.91M6.00 16.00L3.40 16.00M8.93 8.93L7.09 7.09M16.00 6.00L16.00 3.40M23.07 8.93L24.91 7.09"] },
        moon: { stroke: ["M26 18.8A10.6 10.6 0 1 1 13.2 6A8.4 8.4 0 0 0 26 18.8Z"] },
        macos: { stroke: ["M5 4h22a2 2 0 0 1 2 2v14a2 2 0 0 1 -2 2H5a2 2 0 0 1 -2 -2V6a2 2 0 0 1 2 -2Z", "M12 27h8m-4 -5v5"] },
        tvos: { stroke: ["M5 5h22a3 3 0 0 1 3 3v13a3 3 0 0 1 -3 3H5a3 3 0 0 1 -3 -3V8a3 3 0 0 1 3 -3Z", "M11 28h10"] },
        ios: { stroke: ["M13 2h6a4 4 0 0 1 4 4v20a4 4 0 0 1 -4 4h-6a4 4 0 0 1 -4 -4V6a4 4 0 0 1 4 -4Z", "M14 5h4m-4 22h4"] },
        ipados: { stroke: ["M6 5h20a3 3 0 0 1 3 3v16a3 3 0 0 1 -3 3H6a3 3 0 0 1 -3 -3V8a3 3 0 0 1 3 -3Z", "M6 14v4"] },
        back: { stroke: ["M19 7l-9 9l9 9"] },
        check: { stroke: ["M7 16l6 6L26 9"] }
    })

    function resolveFont(id) {
        return fontResolver ? fontResolver(id) : fontFamily
    }

    function indexIn(list, current) {
        for (let i = 0; i < list.length; ++i)
            if (list[i].value === current) return i
        return 0
    }

    function moveIn(list, current, delta) {
        return list[Math.max(0, Math.min(list.length - 1, indexIn(list, current) + delta))].value
    }

    // --- Music apps ---

    property string sourceId: player && player.chosenSource ? player.chosenSource : ""
    // The apps are only looked up from this step on. Main picks the chosen one before this goes.
    property bool watchingSources: false
    onCurrentStepChanged: {
        if (currentStep === "source" && !watchingSources) {
            watchingSources = true
            player.watchSources(true)
        }
    }
    Component.onDestruction: if (watchingSources && player) player.watchSources(false)

    readonly property var sourceOptions: {
        const list = [{ value: "", label: "Automatic", detail: "Whichever app is playing" }]
        if (!showSourceStep)
            return list
        const open = player.sources
        for (const app of open)
            list.push({ value: app.id, label: app.name, detail: app.artist ? app.title + " · " + app.artist : app.title })
        if (sourceId.length > 0 && !open.some(app => app.id === sourceId))
            list.push({ value: sourceId, label: player.chosenSourceName || sourceId, detail: "Not playing anything right now" })
        return list
    }

    readonly property var artworkSwitches: canBleed ? ["bleedArtwork", "animatedCovers", "backdropPulse"] : ["animatedCovers", "backdropPulse"]

    function moveSelection(dx, dy) {
        if (currentStep === "style") {
            uiStyle = moveIn(styleOptions, uiStyle, dx + dy)
        } else if (currentStep === "look") {
            if (dx !== 0) appearance = dx < 0 ? "light" : "dark"
            else if (liquidGlass) commitGlass(glassAppearance - dy * 0.05)
        } else if (currentStep === "lyrics") {
            if (dx !== 0) fontId = moveIn(fontOptions, fontId, dx)
            else lyricsWeight = moveIn(weightOptions, nearestWeight(), dy)
        } else if (currentStep === "source") {
            sourceId = moveIn(sourceOptions, sourceId, dx + dy)
        } else if (dy !== 0) {
            keyRow = keyRow < 0 ? 0 : Math.max(0, Math.min(artworkSwitches.length - 1, keyRow + dy))
        } else {
            keyRow = Math.max(0, keyRow)
            root[artworkSwitches[keyRow]] = dx > 0
        }
    }

    function nearestWeight() {
        let best = weightOptions[0].value
        for (const option of weightOptions)
            if (Math.abs(option.value - lyricsWeight) < Math.abs(best - lyricsWeight)) best = option.value
        return best
    }

    function commitGlass(frac) {
        glassAppearance = Math.round(Math.max(0, Math.min(1, frac)) * 20) / 20
    }

    function go(direction) {
        if (changing || completedSetup)
            return
        if (step + direction < 0 || step + direction >= stepIds.length)
            return
        changing = true
        stepTransition.direction = direction
        stepTransition.start()
    }

    function next() {
        if (changing || completedSetup)
            return
        if (step < stepIds.length - 1) {
            go(1)
            return
        }
        completedSetup = true
        root.setupDone({
            uiStyle: uiStyle,
            theme: appearance,
            liquidGlass: liquidGlass,
            glassAppearance: glassAppearance,
            fontFamily: fontId,
            lyricsWeight: lyricsWeight,
            lineBlur: lineBlur,
            lineScale: lineScale,
            animatedCovers: animatedCovers,
            bleedArtwork: bleedArtwork,
            backdropPulse: backdropPulse,
            source: showSourceStep ? sourceId : undefined
        })
    }

    Keys.onPressed: function (event) {
        event.accepted = true
        if (completedSetup || event.isAutoRepeat && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter))
            return
        switch (event.key) {
        case Qt.Key_Left: moveSelection(-1, 0); break
        case Qt.Key_Right: moveSelection(1, 0); break
        case Qt.Key_Up: moveSelection(0, -1); break
        case Qt.Key_Down: moveSelection(0, 1); break
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
        case Qt.Key_Select:
            next()
            break
        case Qt.Key_Escape:
        case Qt.Key_Back:
            go(-1)
            break
        }
    }
    Keys.onReleased: function (event) { event.accepted = true }

    component SetupIcon: Item {
        id: icon
        property string name: ""
        property color color: "#ffffff"
        property real strokeWidth: 1.7
        readonly property var iconData: root.icons[name] || ({ stroke: [] })

        Item {
            width: 32
            height: 32
            transformOrigin: Item.TopLeft
            scale: icon.width / 32

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: icon.iconData.stroke.length > 0 ? icon.color : "transparent"
                    strokeWidth: icon.strokeWidth
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: icon.iconData.stroke.length > 0 ? icon.iconData.stroke[0] : "M0 0" }
                }
                ShapePath {
                    strokeColor: icon.iconData.stroke.length > 1 ? icon.color : "transparent"
                    strokeWidth: icon.strokeWidth
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: icon.iconData.stroke.length > 1 ? icon.iconData.stroke[1] : "M0 0" }
                }
            }
        }
    }

    component SwitchItem: Item {
        id: switchItem
        property string label: ""
        property string detail: ""
        property bool checked: false
        property bool last: false
        // Marked while the keys or the remote point at it.
        property bool current: false
        signal toggled(bool next)
        width: parent ? parent.width : 0
        height: Math.max(58, copyCol.implicitHeight + 22)

        SmoothRect {
            anchors.fill: parent
            anchors.margins: 4
            radius: 18
            color: "transparent"
            border.width: 2
            border.color: root.inkColor
            visible: switchItem.current
            antialiasing: true
        }

        Column {
            id: copyCol
            anchors.left: parent.left
            anchors.leftMargin: 18
            anchors.right: sw.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            Text {
                width: parent.width
                text: switchItem.label
                color: root.inkColor
                font.family: root.fontFamily
                font.pixelSize: 17
                font.letterSpacing: -0.4
                elide: Text.ElideRight
            }
            InkText {
                width: parent.width
                visible: text.length > 0
                text: switchItem.detail
                color: root.secondaryInk
                font.family: root.fontFamily
                font.pixelSize: 13
                wrapMode: Text.WordWrap
            }
        }

        LiquidGlassSwitch {
            id: sw
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            checked: switchItem.checked
            liquidGlass: root.liquidGlass
            dark: root.dark
            cardBgColor: root.solidCardColor
            onToggled: function (next) { switchItem.toggled(next) }
        }

        Rectangle {
            visible: !switchItem.last
            anchors.bottom: parent.bottom
            x: 18
            width: parent.width - 18
            height: 0.5
            color: root.separatorColor
        }
    }

    // Liquid Glass button (falls back to a flat fill with Liquid Glass off),
    // refracting the scene behind it.
    component SetupGlassButton: Item {
        id: gb
        property real radius: height * 0.5
        property var tint: null
        property color fallbackColor: root.dark ? "#2c2c2e" : "#e3e3e8"
        property Item backdrop: null
        default property alias contentData: gbContent.data
        signal clicked()

        transform: [
            Scale {
                origin.x: gb.width * 0.5
                origin.y: gb.height * 0.5
                xScale: root.liquidGlass ? gbGlass.hostScaleX : (gbMouse.pressed ? 0.96 : 1.0)
                yScale: root.liquidGlass ? gbGlass.hostScaleY : (gbMouse.pressed ? 0.96 : 1.0)
            },
            Translate {
                x: root.liquidGlass ? gbGlass.hostTx : 0
                y: root.liquidGlass ? gbGlass.hostTy : 0
            }
        ]

        LiquidGlassView {
            id: gbGlass
            anchors.fill: parent
            visible: root.liquidGlass
            backdropSource: gb.backdrop
            backdropColor: root.veilColor
            material: "regular"
            dark: root.dark
            glassAppearance: root.glassAppearance
            cornerRadius: gb.radius
            capturePad: 18
            pressScaleAmount: 0.06
            tintColor: gb.tint
        }

        Rectangle {
            anchors.fill: parent
            visible: !root.liquidGlass
            radius: gb.radius
            color: gb.fallbackColor
            antialiasing: true
        }

        Item {
            id: gbContent
            anchors.fill: parent
        }

        MouseArea {
            id: gbMouse
            anchors.fill: parent
            anchors.margins: -4
            enabled: gb.enabled
            preventStealing: true
            cursorShape: Qt.PointingHandCursor
            onPressed: function (ev) {
                if (!root.liquidGlass || !gb.backdrop) return
                const g = mapToItem(gb.backdrop, ev.x, ev.y)
                gbGlass.beginPress(g.x, g.y, ev.x - 4, ev.y - 4)
            }
            onPositionChanged: function (ev) {
                if (!pressed || !root.liquidGlass || !gb.backdrop) return
                const g = mapToItem(gb.backdrop, ev.x, ev.y)
                gbGlass.updatePress(g.x, g.y, ev.x - 4, ev.y - 4)
            }
            onReleased: if (root.liquidGlass) gbGlass.endPress()
            onCanceled: if (root.liquidGlass) gbGlass.endPress()
            onClicked: gb.clicked()
        }
    }

    component SetupTabs: GlassTabs {
        backdropSource: scene
        liquidGlass: root.liquidGlass
        dark: root.dark
        glassAppearance: root.glassAppearance
        fontFamily: root.fontFamily
        inkColor: root.inkColor
        trackColor: root.cardColor
        pickedColor: root.chosenColor
        blendScale: root.panelScale
    }

    // One of a list of choices: a picture, a name and what it means.
    component OptionCard: SmoothRect {
        id: optionCard
        property string label: ""
        property string detail: ""
        property bool selected: false
        // The picture at the start.
        default property alias picture: pictureBox.data
        signal picked()
        height: 66
        radius: 22
        color: selected ? root.chosenColor : root.cardColor
        scale: optionMouse.pressed ? 0.98 : 1
        antialiasing: true
        Behavior on color { ColorAnimation { duration: 220 } }
        Behavior on scale { NumberAnimation { duration: 140 } }

        Item {
            id: pictureBox
            x: 14
            anchors.verticalCenter: parent.verticalCenter
            width: 38
            height: 38
        }
        Column {
            x: 64
            width: parent.width - 64 - 48
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                width: parent.width
                text: optionCard.label
                color: root.inkColor
                font.family: root.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
                font.letterSpacing: -0.4
            }
            InkText {
                width: parent.width
                text: optionCard.detail
                color: root.secondaryInk
                font.family: root.fontFamily
                font.pixelSize: 13
                elide: Text.ElideRight
            }
        }
        SetupIcon {
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            width: 20
            height: 20
            name: "check"
            strokeWidth: 3.6
            color: root.inkColor
            opacity: optionCard.selected ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 160 } }
        }
        MouseArea {
            id: optionMouse
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: optionCard.picked()
        }
    }

    // Text that blends with what is behind it while it is dimmed.
    component InkText: Text {
        // Twice the screen's pixels: text between two of them would come out soft.
        readonly property real pixels: 2 * root.panelScale * appSettings.uiScale * Screen.devicePixelRatio
        layer.enabled: color.a < 0.9
        layer.smooth: true
        layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * pixels)), Math.max(1, Math.ceil(height * pixels)))
        layer.effect: BlendEffect {}
    }

    component Caption: InkText {
        color: root.secondaryInk
        font.family: root.fontFamily
        font.pixelSize: 14
        font.weight: Font.Medium
        leftPadding: 4
    }

    // The scene: the live backdrop under a veil in the chosen appearance. The glass
    // buttons take their picture of this.
    Item {
        id: scene
        anchors.fill: parent
        NumberAnimation on opacity { from: 0; to: 1; duration: 620; easing.type: Easing.OutCubic }

        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: root.backdropSource
            visible: root.backdropSource !== null
            live: true
            // The veil hides the detail, so a small copy is enough.
            textureSize: Qt.size(Math.max(16, Math.ceil(root.width / 3)), Math.max(16, Math.ceil(root.height / 3)))
            smooth: true
        }
        // The preview's colours spread out behind it.
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: preview.colours
            live: true
            textureSize: Qt.size(320, 240)
            smooth: true
            opacity: page.arrive
        }
        Rectangle {
            anchors.fill: parent
            color: root.veilColor
            opacity: root.dark ? 0.56 : 0.74
            Behavior on opacity { NumberAnimation { duration: 280; easing.type: Easing.InOutQuad } }
        }
        MouseArea { anchors.fill: parent; hoverEnabled: true; onPressed: root.keyRow = -1 }
    }

    Item {
        id: page
        anchors.fill: parent
        opacity: 0
        // The preview grows into place while the panel follows from the side.
        property real arrive: 0

        SequentialAnimation {
            running: true
            PauseAnimation { duration: 140 }
            ParallelAnimation {
                NumberAnimation { target: page; property: "opacity"; to: 1; duration: 520; easing.type: Easing.OutCubic }
                NumberAnimation { target: page; property: "arrive"; to: 1; duration: 900; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
            }
        }

        SetupPreview {
            id: preview
            x: root.sideMargin
            y: root.topInset
            width: root.wide ? root.panelX - x - Math.max(32, root.width * 0.045) : root.width - 2 * root.sideMargin
            height: root.wide ? root.height - 2 * root.topInset : Math.min(root.height * 0.4, root.width * 0.8)
            scale: 0.88 + 0.12 * page.arrive
            theme: root.theme
            uiStyle: root.uiStyle
            dark: root.dark
            liquidGlass: root.liquidGlass
            glassAppearance: root.glassAppearance
            fontFamily: root.resolveFont(root.fontId)
            fontWeight: root.lyricsWeight
            lineBlur: root.lineBlur
            lineScale: root.lineScale
            animatedCovers: root.animatedCovers
            bleedArtwork: root.bleedArtwork
            backdropPulse: root.backdropPulse
            showMenu: root.currentStep === "look" && !root.completedSetup
            showPulse: root.currentStep === "artwork"
            showApps: root.currentStep === "source"
            apps: root.sourceOptions.slice(1).map(option => option.value)
            app: root.sourceId
        }

        Item {
            id: panel
            x: root.panelX + (root.wide ? 46 * (1 - page.arrive) : 0)
            y: root.wide ? root.topInset : preview.y + preview.height + 18 + 30 * (1 - page.arrive)
            width: root.panelWidth
            height: (root.height - y - (root.wide ? root.topInset : Math.max(20, root.height * 0.03))) / root.panelScale
            scale: root.panelScale
            transformOrigin: Item.TopLeft

            // Everything between the top and the button; centred when there is room.
            Flickable {
                id: scroller
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: footer.top
                anchors.bottomMargin: 16
                contentWidth: width
                contentHeight: Math.max(height, stepContent.height)
                boundsBehavior: Flickable.StopAtBounds
                interactive: stepContent.height > height + 0.5
                clip: interactive

                Item {
                    id: stepContent
                    width: parent.width
                    y: root.wide ? Math.max(0, (scroller.height - height) / 2) : 0
                    height: stepColumn.implicitHeight
                    enabled: !root.changing
                    property real slide: 0
                    transform: Translate { x: stepContent.slide }

                    SequentialAnimation {
                        id: stepTransition
                        property int direction: 1
                        ParallelAnimation {
                            NumberAnimation { target: stepContent; property: "opacity"; to: 0; duration: 150; easing.type: Easing.InCubic }
                            NumberAnimation { target: stepContent; property: "slide"; to: -stepTransition.direction * 28; duration: 150; easing.type: Easing.InCubic }
                        }
                        ScriptAction {
                            script: {
                                root.step += stepTransition.direction
                                root.keyRow = -1
                                scroller.contentY = 0
                                stepContent.slide = stepTransition.direction * 28
                            }
                        }
                        ParallelAnimation {
                            NumberAnimation { target: stepContent; property: "opacity"; to: 1; duration: 420; easing.type: Easing.OutCubic }
                            NumberAnimation { target: stepContent; property: "slide"; to: 0; duration: 520; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
                        }
                        onFinished: root.changing = false
                    }

                    Column {
                        id: stepColumn
                        width: parent.width

                        Text {
                            width: parent.width
                            text: root.stepInfo[root.currentStep].title
                            color: root.inkColor
                            font.family: root.fontFamily
                            font.pixelSize: root.wide ? 38 : 30
                            font.weight: Font.Bold
                            font.letterSpacing: -0.9
                            wrapMode: Text.WordWrap
                        }
                        Item { width: 1; height: 8 }
                        InkText {
                            width: parent.width
                            text: root.stepInfo[root.currentStep].description
                            color: root.secondaryInk
                            font.family: root.fontFamily
                            font.pixelSize: 17
                            font.letterSpacing: -0.3
                            lineHeight: 1.15
                            wrapMode: Text.WordWrap
                        }
                        Item { width: 1; height: root.wide ? 28 : 18 }
                        Loader {
                            width: parent.width
                            sourceComponent: ({ style: styleStep, look: lookStep, lyrics: lyricsStep, artwork: artworkStep, source: sourceStep })[root.currentStep]
                        }
                    }
                }
            }

            Item {
                id: footer
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 52
                // Makes room for the back button after the first step.
                property real back: root.step > 0 ? 1 : 0
                Behavior on back { NumberAnimation { duration: 460; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }

                SetupGlassButton {
                    width: parent.height
                    height: parent.height
                    backdrop: scene
                    enabled: root.step > 0 && !root.completedSetup
                    opacity: footer.back
                    visible: opacity > 0.01
                    onClicked: root.go(-1)
                    SetupIcon {
                        anchors.centerIn: parent
                        anchors.horizontalCenterOffset: -1
                        width: 21
                        height: 21
                        name: "back"
                        strokeWidth: 2.8
                        color: root.inkColor
                    }
                }

                Rectangle {
                    id: continueButton
                    x: footer.back * (footer.height + 10)
                    width: parent.width - x
                    height: parent.height
                    radius: height / 2
                    color: root.inkColor
                    opacity: root.completedSetup ? 0.6 : 1
                    scale: continueMouse.pressed ? 0.97 : 1
                    antialiasing: true
                    Behavior on scale { NumberAnimation { duration: 260; easing.type: Easing.OutBack } }

                    Text {
                        anchors.centerIn: parent
                        text: root.completedSetup ? "Opening…"
                            : root.step === root.stepIds.length - 1 ? "Start Listening" : "Continue"
                        color: Qt.rgba(1 - root.inkColor.r, 1 - root.inkColor.g, 1 - root.inkColor.b, 1)
                        font.family: root.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.4
                    }
                    MouseArea {
                        id: continueMouse
                        anchors.fill: parent
                        enabled: !root.completedSetup
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.next()
                    }
                }
            }
        }
    }

    // --- Layout ---
    Component {
        id: styleStep
        Column {
            id: styleList
            spacing: 8
            Repeater {
                model: root.styleOptions
                OptionCard {
                    id: styleCard
                    required property var modelData
                    width: styleList.width
                    label: modelData.label
                    detail: modelData.detail
                    selected: root.uiStyle === modelData.value
                    onPicked: root.uiStyle = modelData.value
                    SetupIcon {
                        anchors.centerIn: parent
                        width: 30
                        height: 30
                        strokeWidth: 2
                        name: styleCard.modelData.icon
                        color: root.inkColor
                    }
                }
            }
        }
    }

    readonly property var appearances: [
        { value: "light", label: "Light", icon: "sun" },
        { value: "dark", label: "Dark", icon: "moon" }
    ]
    Component {
        id: appearanceIcon
        SetupIcon {
            property var tabData: null
            property color tint: "#ffffff"
            width: 24
            height: 24
            name: tabData ? tabData.icon : ""
            strokeWidth: 2.6
            color: tint
        }
    }

    // --- Look: light or dark, clear or tinted ---
    Component {
        id: lookStep
        Column {
            spacing: 10

            SetupTabs {
                width: parent.width
                height: 60
                options: root.appearances
                symbol: appearanceIcon
                current: root.dark ? 1 : 0
                onPicked: function (value) { root.appearance = value }
            }

            Item { width: 1; height: 12 }
            Caption { text: "Liquid Glass, from clear to tinted" }

            Item {
                width: parent.width
                height: 56
                enabled: root.liquidGlass
                opacity: root.liquidGlass ? 1.0 : 0.42

                SmoothRect {
                    id: glassSliderCapsule
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 0
                    anchors.rightMargin: 0
                    height: 56
                    radius: 22
                    color: root.cardColor
                    antialiasing: true

                    property real lastGlassValue: root.glassAppearance

                    function triggerClearBounce() {
                        clearBackBounce.restart()
                        clearFrontBounce.restart()
                    }

                    function triggerTintedBounce() {
                        tintedBackBounce.restart()
                        tintedFrontBounce.restart()
                    }

                    function commitGlassValue(frac, forceBounce) {
                        const snapped = Math.round(Math.max(0.0, Math.min(1.0, frac)) * 20.0) / 20.0
                        if (snapped <= 0.0005 && (lastGlassValue > 0.0005 || forceBounce))
                            triggerClearBounce()
                        else if (snapped >= 0.9995 && (lastGlassValue < 0.9995 || forceBounce))
                            triggerTintedBounce()
                        lastGlassValue = snapped
                        root.glassAppearance = snapped
                    }

                    // Clear icon (SF Symbol: capsule.on.rectangle — 2-layer staggered bounce)
                    Item {
                        id: clearIconBtn
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24

                        Item {
                            anchors.centerIn: parent
                            width: 21
                            height: 17
                            opacity: root.glassAppearance <= 0.02 ? 0.88 : 0.52
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            Image {
                                id: clearBackLayer
                                anchors.fill: parent
                                source: "qrc:/shared/icons/sf-glass-clear-back.svg"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                sourceSize.width: 64
                                sourceSize.height: 52
                                transformOrigin: Item.Center
                                layer.enabled: !root.dark
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: root.inkColor
                                }

                                SequentialAnimation {
                                    id: clearBackBounce
                                    NumberAnimation { target: clearBackLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: clearBackLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: clearBackLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                }
                            }

                            Image {
                                id: clearFrontLayer
                                anchors.fill: parent
                                source: "qrc:/shared/icons/sf-glass-clear-front.svg"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                sourceSize.width: 64
                                sourceSize.height: 52
                                transformOrigin: Item.Center
                                layer.enabled: !root.dark
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: root.inkColor
                                }

                                SequentialAnimation {
                                    id: clearFrontBounce
                                    PauseAnimation { duration: 75 }
                                    NumberAnimation { target: clearFrontLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: clearFrontLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: clearFrontLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: glassSliderCapsule.commitGlassValue(0.0, true)
                        }
                    }

                    // Subtle detent dots at 0%, 50%, 100% under the slider track
                    Item {
                        anchors.left: glassAppearanceSlider.left
                        anchors.right: glassAppearanceSlider.right
                        anchors.leftMargin: glassAppearanceSlider.contractedWidth * 0.5
                        anchors.rightMargin: glassAppearanceSlider.contractedWidth * 0.5
                        y: glassAppearanceSlider.y + glassAppearanceSlider.height + 2
                        height: 4

                        Repeater {
                            model: 3
                            Rectangle {
                                required property int index
                                x: (parent.width * (index / 2.0)) - width * 0.5
                                anchors.verticalCenter: parent.verticalCenter
                                width: 3
                                height: 3
                                radius: 1.5
                                color: root.inkColor
                                opacity: 0.28
                            }
                        }
                    }

                    LiquidGlassSlider {
                        id: glassAppearanceSlider
                        anchors.left: clearIconBtn.right
                        anchors.leftMargin: 10
                        anchors.right: tintedIconBtn.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 28
                        trackHeight: 6
                        contractedWidth: 38
                        contractedHeight: 24
                        expandedWidth: 56
                        expandedHeight: 36
                        wheelEnabled: false
                        value: root.glassAppearance
                        liquidGlass: root.liquidGlass
                        dark: root.dark
                        cardBgColor: root.solidCardColor
                        minimumTrackColor: root.sliderTrackColor
                        maximumTrackColor: root.sliderTrackColor
                        onMoved: function (frac) {
                            glassSliderCapsule.commitGlassValue(frac, false)
                        }
                    }

                    // Tinted icon (SF Symbol: capsule.on.rectangle.fill — 2-layer staggered bounce)
                    Item {
                        id: tintedIconBtn
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24

                        Item {
                            anchors.centerIn: parent
                            width: 22
                            height: 18
                            opacity: root.glassAppearance >= 0.98 ? 0.90 : 0.58
                            Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                            Image {
                                id: tintedBackLayer
                                anchors.fill: parent
                                source: "qrc:/shared/icons/sf-glass-tinted-back.svg"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                sourceSize.width: 66
                                sourceSize.height: 54
                                transformOrigin: Item.Center
                                layer.enabled: !root.dark
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: root.inkColor
                                }

                                SequentialAnimation {
                                    id: tintedBackBounce
                                    NumberAnimation { target: tintedBackLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: tintedBackLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: tintedBackLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                }
                            }

                            Image {
                                id: tintedFrontLayer
                                anchors.fill: parent
                                source: "qrc:/shared/icons/sf-glass-tinted-front.svg"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                sourceSize.width: 66
                                sourceSize.height: 54
                                transformOrigin: Item.Center
                                layer.enabled: !root.dark
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: root.inkColor
                                }

                                SequentialAnimation {
                                    id: tintedFrontBounce
                                    PauseAnimation { duration: 75 }
                                    NumberAnimation { target: tintedFrontLayer; property: "scale"; to: 1.2; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: tintedFrontLayer; property: "scale"; to: 0.85; duration: 200; easing.type: Easing.InOutQuad }
                                    NumberAnimation { target: tintedFrontLayer; property: "scale"; to: 1.0; duration: 200; easing.type: Easing.InOutQuad }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -6
                            cursorShape: Qt.PointingHandCursor
                            onClicked: glassSliderCapsule.commitGlassValue(1.0, true)
                        }
                    }
                }
            }
        }
    }

    // --- Lyrics: font, weight and movement ---
    Component {
        id: lyricsStep
        Column {
            spacing: 10

            Row {
                id: fontRow
                width: parent.width
                spacing: 8
                readonly property real tileW: (width - spacing * (root.fontOptions.length - 1)) / root.fontOptions.length

                Repeater {
                    model: root.fontOptions
                    SmoothRect {
                        id: fontTile
                        required property var modelData
                        readonly property bool selected: root.fontId === modelData.value
                        width: fontRow.tileW
                        height: 78
                        radius: 20
                        color: selected ? root.chosenColor : root.cardColor
                        scale: fontMouse.pressed ? 0.95 : 1
                        antialiasing: true
                        Behavior on color { ColorAnimation { duration: 220 } }
                        Behavior on scale { NumberAnimation { duration: 140 } }

                        Column {
                            anchors.centerIn: parent
                            spacing: 3
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "Aa"
                                // One height for all, or the names below don't line up.
                                height: 30
                                verticalAlignment: Text.AlignVCenter
                                color: root.inkColor
                                font.family: root.resolveFont(fontTile.modelData.value)
                                font.pixelSize: 25
                                font.weight: Font.Bold
                            }
                            InkText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: fontTile.modelData.label
                                color: fontTile.selected ? root.inkColor : root.secondaryInk
                                font.family: root.fontFamily
                                font.pixelSize: 12
                            }
                        }
                        MouseArea {
                            id: fontMouse
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.fontId = fontTile.modelData.value
                        }
                    }
                }
            }

            SetupTabs {
                width: parent.width
                height: 52
                options: root.weightOptions
                current: root.indexIn(root.weightOptions, root.nearestWeight())
                onPicked: function (value) { root.lyricsWeight = value }
            }

            SmoothRect {
                width: parent.width
                height: movementRows.height
                radius: 22
                color: root.cardColor
                Column {
                    id: movementRows
                    width: parent.width
                    SwitchItem {
                        label: "Line blur"
                        detail: "Soften the lines around the one being sung."
                        checked: root.lineBlur
                        onToggled: function (next) { root.lineBlur = next }
                    }
                    SwitchItem {
                        label: "Line scale"
                        detail: "Enlarge the current line as it plays."
                        checked: root.lineScale
                        last: true
                        onToggled: function (next) { root.lineScale = next }
                    }
                }
            }
        }
    }

    // --- Artwork and background ---
    Component {
        id: artworkStep
        SmoothRect {
            height: artworkRows.height
            radius: 22
            color: root.cardColor

            Column {
                id: artworkRows
                width: parent.width
                SwitchItem {
                    // Not every layout can do it.
                    visible: root.canBleed
                    current: root.keyRow >= 0 && root.artworkSwitches[root.keyRow] === "bleedArtwork"
                    label: "Immersive artwork"
                    detail: "Melt the cover into the background."
                    checked: root.bleedArtwork
                    onToggled: function (next) { root.bleedArtwork = next }
                }
                SwitchItem {
                    current: root.keyRow >= 0 && root.artworkSwitches[root.keyRow] === "animatedCovers"
                    label: "Animated covers"
                    detail: "Play moving covers when a song has one."
                    checked: root.animatedCovers
                    onToggled: function (next) { root.animatedCovers = next }
                }
                SwitchItem {
                    current: root.keyRow >= 0 && root.artworkSwitches[root.keyRow] === "backdropPulse"
                    label: "Backdrop pulse"
                    detail: "Pulse the background with the music."
                    checked: root.backdropPulse
                    last: true
                    onToggled: function (next) { root.backdropPulse = next }
                }
            }
        }
    }

    // --- Music app ---
    Component {
        id: sourceStep
        Column {
            id: sourceList
            spacing: 8
            Repeater {
                model: root.sourceOptions
                OptionCard {
                    id: sourceCard
                    required property var modelData
                    width: sourceList.width
                    label: modelData.label
                    detail: modelData.detail
                    selected: root.sourceId === modelData.value
                    onPicked: root.sourceId = modelData.value
                    AppPicture { anchors.fill: parent; app: sourceCard.modelData.value }
                }
            }
            Caption {
                width: parent.width
                topPadding: 6
                visible: root.sourceOptions.length < 2
                text: "Open your music app and it will show up here."
                wrapMode: Text.WordWrap
            }
        }
    }
}
