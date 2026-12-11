pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import YourLyrics
import "../lyrics"
import "../solarium"

// First-launch setup flow shown by HelloScreen after "Get Started", laid out
// like iOS onboarding: back button top left, left-aligned title and
// description, the step's content, and a full-width Continue button.
// Steps: interface style, appearance, Liquid Glass (clear <-> tinted with a
// live preview), lyrics font, lyrics & artwork effects.
Item {
    id: root

    property Item backdropSource: null
    property var theme: null
    // mainWindow.resolvedFontFamily: font id -> family name.
    property var fontResolver: null
    property string initialUiStyle: "macos"
    property string initialTheme: "dark"
    property bool initialLiquidGlass: true

    // Emitted on "Start Listening" with every chosen setting.
    signal setupDone(var settings)

    property int step: 0
    property string uiStyle: ["macos", "tvos", "ios", "ipados"].indexOf(initialUiStyle) >= 0 ? initialUiStyle : "macos"
    property string appearance: initialTheme === "light" ? "light" : "dark"
    property bool liquidGlass: initialLiquidGlass
    property real glassAppearance: appSettings.glassAppearance
    property string fontId: appSettings.fontFamily
    property int lyricsWeight: appSettings.lyricsWeight
    property bool lineBlur: appSettings.lineBlur
    property bool lineScale: appSettings.lineScale
    property bool animatedCovers: appSettings.animatedCovers
    property bool bleedArtwork: appSettings.bleedArtwork
    property bool backdropPulse: appSettings.backdropPulse
    property bool changing: false
    property bool completedSetup: false

    readonly property bool dark: appearance === "dark"
    readonly property color bgColor: dark ? "#000000" : "#f2f2f7"
    readonly property color inkColor: dark ? "#ffffff" : "#000000"
    readonly property color secondaryInk: dark ? "#99ebebf5" : "#993c3c43"
    readonly property color groupBgColor: dark ? "#1c1c1e" : "#ffffff"
    readonly property color separatorColor: dark ? "#7a545458" : "#1f3c3c43"
    readonly property color accentColor: dark ? "#0a84ff" : "#007aff"
    readonly property color trackColor: dark ? "#3a3a3c" : "#e5e5ea"
    readonly property color sliderTrackColor: dark ? "#5c787880" : "#38787880"
    readonly property string fontFamily: theme ? theme.fontFamily : "SF Pro Display"
    readonly property real contentWidth: Math.min(480, width - (width <= 480 ? 40 : 56))
    readonly property real headerTop: (theme ? theme.titlebarHeight : 38) + 10

    // Android and Android TV have a fixed layout: no Interface Style step.
    readonly property bool showStyleStep: Qt.platform.os !== "android" && !appSettings.isAndroidTv
    readonly property var stepIds: showStyleStep
        ? ["style", "appearance", "glass", "font", "effects"]
        : ["appearance", "glass", "font", "effects"]
    readonly property string currentStep: stepIds[step]
    readonly property var stepInfo: ({
        style: { title: "Interface Style", description: "Choose how your player is arranged. You can change this anytime in Settings." },
        appearance: { title: "Appearance", description: "Choose a light or dark look for menus, sheets and controls." },
        glass: { title: "Liquid Glass", description: "Slide from clear to tinted, to reveal content beneath or add more opacity." },
        font: { title: "Lyrics Font", description: "Pick the typeface and weight your lyrics are set in." },
        effects: { title: "Lyrics & Artwork", description: "Choose how lyrics and artwork come to life while you listen." }
    })

    readonly property var styleOptions: [
        { value: "macos", label: "macOS", detail: "The classic desktop experience", icon: "macos" },
        { value: "tvos", label: "tvOS", detail: "A spacious, cinematic view", icon: "tvos" },
        { value: "ios", label: "iOS", detail: "Compact and familiar", icon: "ios" },
        { value: "ipados", label: "iPadOS", detail: "More room for music and lyrics", icon: "ipados" }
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

    function moveIn(list, current, delta) {
        let index = 0
        for (let i = 0; i < list.length; ++i) {
            if (list[i].value === current) index = i
        }
        return list[Math.max(0, Math.min(list.length - 1, index + delta))].value
    }

    function moveSelection(delta) {
        if (currentStep === "style") uiStyle = moveIn(styleOptions, uiStyle, delta)
        else if (currentStep === "appearance") appearance = delta < 0 ? "light" : "dark"
        else if (currentStep === "glass" && liquidGlass) commitGlass(glassAppearance + delta * 0.05)
        else if (currentStep === "font") fontId = moveIn(fontOptions, fontId, delta)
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
            backdropPulse: backdropPulse
        })
    }

    Keys.onPressed: function (event) {
        event.accepted = true
        if (completedSetup || event.isAutoRepeat && (event.key === Qt.Key_Return || event.key === Qt.Key_Enter))
            return
        switch (event.key) {
        case Qt.Key_Up:
        case Qt.Key_Left:
            moveSelection(-1)
            break
        case Qt.Key_Down:
        case Qt.Key_Right:
            moveSelection(1)
            break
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

    // Small tinted SF Symbol image (white artwork, recoloured in light mode).
    component Symbol: Image {
        id: symbol
        property color tint: root.inkColor
        fillMode: Image.PreserveAspectFit
        smooth: true
        mipmap: true
        sourceSize.width: width * 3
        sourceSize.height: height * 3
        layer.enabled: !root.dark
        layer.smooth: true
        layer.effect: MultiEffect {
            colorization: 1.0
            colorizationColor: symbol.tint
        }
    }

    // iOS selection badge: filled accent circle with a check, or an empty ring.
    component RadioBadge: Rectangle {
        id: badge
        property bool checked: false
        width: 24
        height: 24
        radius: 12
        color: checked ? root.accentColor : "transparent"
        border.width: checked ? 0 : 1.5
        border.color: root.dark ? "#5cebebf5" : "#4d3c3c43"
        antialiasing: true
        Behavior on color { ColorAnimation { duration: 160 } }

        SetupIcon {
            anchors.centerIn: parent
            width: 15
            height: 15
            name: "check"
            strokeWidth: 3.4
            color: "#ffffff"
            opacity: badge.checked ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 140 } }
        }
    }

    component SwitchItem: Item {
        id: switchItem
        property string label: ""
        property string detail: ""
        property bool checked: false
        property bool last: false
        signal toggled(bool next)
        width: parent ? parent.width : 0
        height: Math.max(58, copyCol.implicitHeight + 22)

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
            Text {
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
            cardBgColor: root.groupBgColor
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

    // Example word-timed TTML for the lyrics preview (original text).
    readonly property var previewLyricLines: [
        "Every word lands right on time",
        "Lighting up as the music plays",
        "Sing along, the night is ours",
        "Every line is yours to keep"
    ]
    // Words held past a second get the renderer's emphasis (glow, lift, stagger).
    readonly property var previewHeldWords: ({ "time": 1.4, "plays": 1.5, "night": 1.1, "ours": 1.6, "keep": 1.8 })
    readonly property real previewLoop: previewTtmlData.loop
    readonly property string previewTtml: previewTtmlData.ttml
    readonly property var previewTtmlData: {
        const fmt = function (t) { return t.toFixed(3) }
        let t = 0.6
        let body = ""
        for (const line of previewLyricLines) {
            const words = line.split(" ")
            const lineStart = t
            let spans = []
            for (const w of words) {
                const held = previewHeldWords[w.replace(/[^A-Za-z]/g, "").toLowerCase()]
                const d = held !== undefined ? held : 0.22 + 0.05 * w.length
                spans.push('<span begin="' + fmt(t) + '" end="' + fmt(t + d) + '">' + w + '</span>')
                t += d
            }
            body += '<p begin="' + fmt(lineStart) + '" end="' + fmt(t) + '" ttm:agent="v1">' + spans.join(" ") + '</p>'
            t += 0.55
        }
        const loop = t + 1.2
        return { loop: loop, ttml: '<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"'
            + ' xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">'
            + '<head><metadata><ttm:agent type="person" xml:id="v1"/></metadata></head>'
            + '<body dur="' + fmt(loop) + '"><div begin="0.600" end="' + fmt(t) + '">' + body + '</div></body></tt>' }
    }
    readonly property var previewLines: lyricsEngine.parseLyricsText(previewTtml, "ttml")

    // Lyrics card: the example TTML played through the player's own
    // LyricsColumn (LyricLineItem fill, emphasis, plus-lighter blend, spring
    // stagger, line blur/scale) on a separate engine, over the live backdrop.
    component LyricsPreview: Item {
        id: lp
        property real clock: 0
        readonly property bool playing: root.currentStep === "font" && lp.visible

        LyricsSpringEngine {
            id: previewEngine
            lineBlur: root.lineBlur
            lineScale: root.lineScale
            enhancedLineContrast: appSettings.enhancedLineContrast
            lineFadeTransition: appSettings.lineFadeTransition
            fadeCompletedLines: appSettings.fadeCompletedLines
            accelerateFill: appSettings.accelerateFill
        }

        // Stand-in for playerBackend: the example TTML on a looping clock.
        QtObject {
            id: previewPlayer
            readonly property var lyrics: root.previewLines
            readonly property bool playing: lp.playing
            readonly property bool lyricsLoading: false
            readonly property real position: lp.clock
            function livePosition() { return lp.clock }
            function seek(t) { lp.clock = Math.max(0, t) }
        }

        QtObject {
            id: previewTheme
            readonly property string fontFamily: root.resolveFont(root.fontId)
            readonly property string arabicFontFamily: root.theme && root.theme.arabicFontFamily ? root.theme.arabicFontFamily : fontFamily
            readonly property real lyricsLineHeight: root.theme && root.theme.lyricsLineHeight ? root.theme.lyricsLineHeight : 1.2
            readonly property real lyricsWidthCoefficient: root.theme && root.theme.lyricsWidthCoefficient ? root.theme.lyricsWidthCoefficient : 1.0
        }

        FrameAnimation {
            running: lp.playing
            onTriggered: lp.clock = (lp.clock + frameTime) % root.previewLoop
        }

        Rectangle {
            id: lpMask
            anchors.fill: parent
            radius: 26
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
                maskSource: lpMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "#3b2a5c" }
                    GradientStop { position: 1; color: "#1d2c4a" }
                }
            }

            ShaderEffectSource {
                anchors.fill: parent
                visible: root.backdropSource !== null
                sourceItem: root.backdropSource
                live: true
                hideSource: false
            }

            LyricsColumn {
                x: 22
                y: 18
                width: parent.width - 44
                height: parent.height - 18
                uiStyle: "ios"
                // No player controls under the card: keep the lower fade open.
                controlsIdle: true
                nowPlaying: previewPlayer
                theme: previewTheme
                engine: previewEngine
                windowWidth: width
                windowHeight: height
                fontWeight: root.lyricsWeight
                useLineBlur: root.lineBlur
            }
        }
    }

    // Liquid Glass button (falls back to a flat fill with Liquid Glass off),
    // refracting the setup page behind it.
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
            backdropColor: root.bgColor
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

    // Solid iOS background over the backdrop; follows the chosen appearance.
    Rectangle {
        id: background
        anchors.fill: parent
        color: root.bgColor
        Behavior on color { ColorAnimation { duration: 260 } }
        NumberAnimation on opacity { from: 0; to: 1; duration: 520; easing.type: Easing.OutCubic }

        MouseArea { anchors.fill: parent }
    }

    Item {
        id: page
        anchors.fill: parent
        opacity: 0
        property real rise: 30
        transform: Translate { y: page.rise }

        SequentialAnimation {
            running: true
            PauseAnimation { duration: 120 }
            ParallelAnimation {
                NumberAnimation { target: page; property: "opacity"; to: 1; duration: 640; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
                NumberAnimation { target: page; property: "rise"; to: 0; duration: 640; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
            }
        }

        // Back button (top left), shown after the first step.
        SetupGlassButton {
            id: backButton
            x: (root.width - root.contentWidth) * 0.5 - 4
            y: root.headerTop
            width: 44
            height: 44
            backdrop: scroller
            enabled: root.step > 0 && !root.completedSetup
            opacity: root.step > 0 ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { NumberAnimation { duration: 220 } }
            onClicked: root.go(-1)

            SetupIcon {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: -1
                width: 20
                height: 20
                name: "back"
                strokeWidth: 2.8
                color: root.inkColor
            }
        }

        Flickable {
            id: scroller
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: backButton.bottom
            anchors.topMargin: 14
            anchors.bottom: footer.top
            anchors.bottomMargin: 12
            contentWidth: width
            contentHeight: stepContent.height + 12
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentHeight > height + 0.5
            clip: true

            Item {
                id: stepContent
                x: (scroller.width - root.contentWidth) * 0.5
                width: root.contentWidth
                height: stepColumn.implicitHeight
                enabled: !root.changing
                property real slide: 0
                transform: Translate { x: stepContent.slide }

                SequentialAnimation {
                    id: stepTransition
                    property int direction: 1
                    ParallelAnimation {
                        NumberAnimation { target: stepContent; property: "opacity"; to: 0; duration: 170; easing.type: Easing.InCubic }
                        NumberAnimation { target: stepContent; property: "slide"; to: -stepTransition.direction * 40; duration: 170; easing.type: Easing.InCubic }
                    }
                    ScriptAction {
                        script: {
                            root.step += stepTransition.direction
                            scroller.contentY = 0
                            stepContent.slide = stepTransition.direction * 40
                        }
                    }
                    ParallelAnimation {
                        NumberAnimation { target: stepContent; property: "opacity"; to: 1; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
                        NumberAnimation { target: stepContent; property: "slide"; to: 0; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1] }
                    }
                    onFinished: root.changing = false
                }

                Column {
                    id: stepColumn
                    width: parent.width
                    spacing: 0

                    Text {
                        width: parent.width
                        text: root.stepInfo[root.currentStep].title
                        color: root.inkColor
                        font.family: root.fontFamily
                        font.pixelSize: 30
                        font.weight: Font.Bold
                        font.letterSpacing: -0.6
                        wrapMode: Text.WordWrap
                        Behavior on color { ColorAnimation { duration: 260 } }
                    }

                    Item { width: 1; height: 6 }

                    Text {
                        width: parent.width
                        text: root.stepInfo[root.currentStep].description
                        color: root.secondaryInk
                        font.family: root.fontFamily
                        font.pixelSize: 17
                        font.letterSpacing: -0.3
                        lineHeight: 1.18
                        wrapMode: Text.WordWrap
                    }

                    Item { width: 1; height: 26 }

                    Loader {
                        width: parent.width
                        sourceComponent: ({ style: styleStep, appearance: appearanceStep, glass: glassStep, font: fontStep, effects: effectsStep })[root.currentStep]
                    }
                }
            }
        }

        // Full-width Continue button
        Item {
            id: footer
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Math.max(28, root.height * 0.04)
            width: root.contentWidth
            height: 54

            SetupGlassButton {
                id: continueButton
                anchors.fill: parent
                backdrop: scroller
                tint: root.dark ? [0.02, 0.48, 1.0, 0.82] : [0.0, 0.478, 1.0, 0.86]
                fallbackColor: root.accentColor
                enabled: !root.completedSetup
                opacity: root.completedSetup ? 0.6 : 1
                onClicked: root.next()

                Text {
                    anchors.centerIn: parent
                    text: root.completedSetup ? "Opening…"
                        : root.step === root.stepIds.length - 1 ? "Start Listening" : "Continue"
                    color: "#ffffff"
                    font.family: root.fontFamily
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.4
                }
            }
        }
    }

    // --- Step 1: interface style, 2x2 tiles ---
    Component {
        id: styleStep
        Grid {
            id: grid
            columns: 2
            spacing: 12
            readonly property real tileW: (width - spacing) / 2

            Repeater {
                model: root.styleOptions
                delegate: Rectangle {
                    id: tile
                    required property var modelData
                    readonly property bool selected: root.uiStyle === modelData.value
                    width: grid.tileW
                    height: 132
                    radius: 22
                    color: root.groupBgColor
                    border.width: selected ? 2.5 : 0
                    border.color: root.accentColor
                    scale: tileMouse.pressed ? 0.97 : 1
                    antialiasing: true
                    Behavior on scale { NumberAnimation { duration: 140 } }

                    SetupIcon {
                        x: 16
                        y: 16
                        width: 34
                        height: 34
                        strokeWidth: 1.9
                        name: tile.modelData.icon
                        color: tile.selected ? root.accentColor : root.inkColor
                    }

                    RadioBadge {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 14
                        checked: tile.selected
                    }

                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 16
                        spacing: 2
                        Text {
                            width: parent.width
                            text: tile.modelData.label
                            color: root.inkColor
                            font.family: root.fontFamily
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            font.letterSpacing: -0.4
                        }
                        Text {
                            width: parent.width
                            text: tile.modelData.detail
                            color: root.secondaryInk
                            font.family: root.fontFamily
                            font.pixelSize: 13
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }

                    MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.uiStyle = tile.modelData.value
                    }
                }
            }
        }
    }

    // --- Step 2: appearance, two phone previews with radio badges ---
    Component {
        id: appearanceStep
        Rectangle {
            id: appearanceCard
            height: 330
            radius: 26
            color: root.groupBgColor
            Behavior on color { ColorAnimation { duration: 260 } }

            Row {
                anchors.centerIn: parent
                spacing: Math.min(56, appearanceCard.width * 0.12)

                Repeater {
                    model: [ { value: "light", label: "Light" }, { value: "dark", label: "Dark" } ]
                    delegate: Column {
                        id: choice
                        required property var modelData
                        readonly property bool selected: root.appearance === modelData.value
                        readonly property bool isDark: modelData.value === "dark"
                        spacing: 12

                        // Mini player mockup
                        Rectangle {
                            id: phone
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 112
                            height: 222
                            radius: 24
                            color: choice.isDark ? "#000000" : "#f2f2f7"
                            border.width: choice.isDark ? 1.5 : 1
                            border.color: choice.isDark ? "#48484a" : "#d1d1d6"
                            scale: phoneMouse.pressed ? 0.96 : 1
                            antialiasing: true
                            Behavior on scale { NumberAnimation { duration: 140 } }

                            Rectangle {
                                x: 14; y: 22
                                width: 34; height: 34; radius: 7
                                gradient: Gradient {
                                    GradientStop { position: 0; color: "#ff6b8b" }
                                    GradientStop { position: 1; color: "#7b5cff" }
                                }
                            }
                            Rectangle { x: 54; y: 28; width: 44; height: 6; radius: 3; color: choice.isDark ? "#ffffff" : "#1c1c1e" }
                            Rectangle { x: 54; y: 40; width: 30; height: 5; radius: 2.5; color: choice.isDark ? "#66ffffff" : "#668e8e93" }
                            Column {
                                x: 14; y: 76
                                spacing: 9
                                Repeater {
                                    model: [78, 64, 82, 50]
                                    Rectangle {
                                        required property int modelData
                                        required property int index
                                        width: modelData; height: 8; radius: 4
                                        color: choice.isDark ? (index === 1 ? "#ffffff" : "#40ffffff")
                                                             : (index === 1 ? "#1c1c1e" : "#331c1c1e")
                                    }
                                }
                            }
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 172
                                width: 84; height: 26; radius: 13
                                color: choice.isDark ? "#2c2c2e" : "#ffffff"
                                border.width: choice.isDark ? 0 : 0.5
                                border.color: "#d1d1d6"
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 14
                                    Repeater {
                                        model: 3
                                        Rectangle {
                                            required property int index
                                            width: index === 1 ? 9 : 7; height: width; radius: width / 2
                                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                            color: choice.isDark ? "#ffffff" : "#1c1c1e"
                                        }
                                    }
                                }
                            }

                            MouseArea {
                                id: phoneMouse
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.appearance = choice.modelData.value
                            }
                        }

                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: choice.modelData.label
                            color: root.inkColor
                            font.family: root.fontFamily
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }

                        RadioBadge {
                            anchors.horizontalCenter: parent.horizontalCenter
                            checked: choice.selected
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -8
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.appearance = choice.modelData.value
                            }
                        }
                    }
                }
            }
        }
    }

    // --- Step 3: Liquid Glass, copied from the Settings Liquid Glass page ---
    Component {
        id: glassStep
        Column {
            spacing: 16

            // Scrollable Apple Park photo feed with floating interactive Liquid Glass controls
            Item {
                id: glassPreviewWrapper
                width: parent.width
                height: 376

                Rectangle {
                    id: glassPreviewMask
                    anchors.fill: glassPreviewCard
                    radius: 34
                    color: "white"
                    antialiasing: true
                    visible: false
                    layer.enabled: true
                    layer.smooth: true
                }

                Item {
                    id: glassPreviewCard
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 0
                    anchors.rightMargin: 0
                    height: 376
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: glassPreviewMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    // Backdrop container sampled by the floating Liquid Glass controls
                    Item {
                        id: previewBackdrop
                        anchors.fill: parent

                        Rectangle {
                            anchors.fill: parent
                            color: root.groupBgColor
                        }

                        Flickable {
                            id: previewFeed
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.DragAndOvershootBounds
                            flickableDirection: Flickable.VerticalFlick
                            contentWidth: width
                            contentHeight: previewFeedCol.implicitHeight
                            readonly property real initialScrollY: 0
                            contentY: initialScrollY

                            Column {
                                id: previewFeedCol
                                width: previewFeed.width
                                bottomPadding: 92
                                spacing: 20

                                // Full-bleed Apple Park hero photo + Welcome header
                                Column {
                                    width: previewFeedCol.width
                                    spacing: 16

                                    Image {
                                        width: parent.width
                                        height: 318
                                        source: "qrc:/shared/preview/apple-park.jpg"
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        mipmap: true
                                        asynchronous: true
                                    }

                                    Column {
                                        width: parent.width - 32
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        spacing: 2

                                        Text {
                                            width: parent.width
                                            text: "Welcome to Apple Park"
                                            color: root.inkColor
                                            font.family: root.fontFamily
                                            font.pixelSize: 25
                                            font.weight: Font.Bold
                                            font.letterSpacing: -0.5
                                        }

                                        Text {
                                            width: parent.width
                                            text: "Cupertino, California"
                                            color: root.inkColor
                                            opacity: 0.52
                                            font.family: root.fontFamily
                                            font.pixelSize: 22
                                            font.weight: Font.DemiBold
                                            font.letterSpacing: -0.4
                                            bottomPadding: 10
                                        }

                                        Text {
                                            width: parent.width
                                            text: "Learn about the design and history of Apple Park, and discover its unique nature and beauty."
                                            color: root.inkColor
                                            opacity: 0.90
                                            font.family: root.fontFamily
                                            font.pixelSize: 15
                                            font.weight: Font.Medium
                                            lineHeight: 1.24
                                            wrapMode: Text.WordWrap
                                        }
                                    }
                                }

                                // Inset Apple Park story cards matching the feed order
                                Repeater {
                                    model: [
                                        {
                                            image: "qrc:/shared/preview/architecture.jpg",
                                            title: "The Architecture",
                                            body: "Apple Park was made for walking and exploring. The innovative design elements emphasize openness and connection to nature."
                                        },
                                        {
                                            image: "qrc:/shared/preview/pond.jpg",
                                            title: "The Pond",
                                            body: "With gently lapping waves and a surrounding of trees, it’s one of the most serene spots on campus."
                                        },
                                        {
                                            image: "qrc:/shared/preview/rainbow.jpg",
                                            title: "The Rainbow",
                                            body: "One of the most iconic features of Apple Park, the Rainbow brings much joy to all who experience it."
                                        }
                                    ]

                                    Column {
                                        id: previewStory
                                        required property var modelData
                                        required property int index
                                        width: previewFeedCol.width
                                        spacing: 14

                                        Item {
                                            width: parent.width - 32
                                            height: 214
                                            anchors.horizontalCenter: parent.horizontalCenter

                                            Rectangle {
                                                id: storyPhotoMask
                                                anchors.fill: parent
                                                radius: 22
                                                color: "white"
                                                antialiasing: true
                                                visible: false
                                                layer.enabled: true
                                                layer.smooth: true
                                            }

                                            Image {
                                                anchors.fill: parent
                                                source: previewStory.modelData.image
                                                fillMode: Image.PreserveAspectCrop
                                                smooth: true
                                                mipmap: true
                                                asynchronous: true
                                                layer.enabled: true
                                                layer.smooth: true
                                                layer.effect: MultiEffect {
                                                    maskEnabled: true
                                                    maskSource: storyPhotoMask
                                                    maskThresholdMin: 0.5
                                                    maskSpreadAtMin: 1.0
                                                }
                                            }
                                        }

                                        Column {
                                            width: parent.width - 32
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            spacing: 5

                                            Text {
                                                width: parent.width
                                                text: previewStory.modelData.title
                                                color: root.inkColor
                                                font.family: root.fontFamily
                                                font.pixelSize: 19
                                                font.weight: Font.Bold
                                                font.letterSpacing: -0.3
                                            }

                                            Text {
                                                width: parent.width
                                                text: previewStory.modelData.body
                                                color: root.inkColor
                                                opacity: 0.90
                                                font.family: root.fontFamily
                                                font.pixelSize: 15
                                                font.weight: Font.Medium
                                                lineHeight: 1.24
                                                wrapMode: Text.WordWrap
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Subtle right-edge scroll indicator inside the preview card
                        Rectangle {
                            readonly property real trackTop: 28
                            readonly property real trackH: Math.max(1, parent.height - 56)
                            readonly property real ratio: Math.min(1.0, Math.max(0.08, previewFeed.visibleArea.heightRatio))
                            readonly property real pos: Math.min(1.0 - ratio, Math.max(0.0, previewFeed.visibleArea.yPosition))
                            anchors.right: parent.right
                            anchors.rightMargin: 5
                            y: trackTop + pos * trackH
                            width: 3
                            height: Math.max(24, ratio * trackH)
                            radius: 1.5
                            color: root.inkColor
                            opacity: previewFeed.moving ? 0.45 : (previewFeed.contentY > 2 ? 0.24 : 0.0)
                            Behavior on opacity { NumberAnimation { duration: 180 } }
                        }
                    }

                    // Floating bottom Liquid Glass filter button + Search pill
                    Item {
                        id: previewFloatingBar
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 22
                        anchors.rightMargin: 22
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 20
                        height: 48

                        // Circular Liquid Glass filter button (SF Symbol: line.3.horizontal.decrease)
                        Item {
                            id: previewFilterBtn
                            width: 48
                            height: 48
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter

                            transform: [
                                Scale {
                                    origin.x: previewFilterBtn.width * 0.5
                                    origin.y: previewFilterBtn.height * 0.5
                                    xScale: root.liquidGlass ? previewFilterGlass.hostScaleX : (previewFilterMouse.pressed ? 0.95 : 1.0)
                                    yScale: root.liquidGlass ? previewFilterGlass.hostScaleY : (previewFilterMouse.pressed ? 0.95 : 1.0)
                                },
                                Translate {
                                    x: root.liquidGlass ? previewFilterGlass.hostTx : 0
                                    y: root.liquidGlass ? previewFilterGlass.hostTy : 0
                                }
                            ]

                            SoftShadow {
                                anchors.fill: parent
                                offsetY: 6
                                radius: 24
                                blur: 20
                                spread: 0
                                color: "#38000000"
                            }

                            LiquidGlassView {
                                id: previewFilterGlass
                                anchors.fill: parent
                                visible: root.liquidGlass
                                backdropSource: previewBackdrop
                                material: "regular"
                                dark: root.dark
                                glassAppearance: root.glassAppearance
                                cornerRadius: 24
                                capturePad: 20
                                pressScaleAmount: 0.10
                                pressTranslateAmount: 9.0
                                pressGrowPx: 6.0
                                liveCapture: root.currentStep === "glass"
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: !root.liquidGlass
                                radius: 24
                                color: root.dark ? "#cc242428" : "#d9f6f6fa"
                                border.width: 1
                                border.color: root.dark ? "#29ffffff" : "#24000000"
                                antialiasing: true
                            }

                            Image {
                                anchors.centerIn: parent
                                width: 20
                                height: 13
                                source: "qrc:/shared/icons/sf-filter.svg"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                sourceSize.width: 60
                                sourceSize.height: 40
                                layer.enabled: !root.dark
                                layer.smooth: true
                                layer.effect: MultiEffect {
                                    colorization: 1.0
                                    colorizationColor: root.inkColor
                                }
                            }

                            MouseArea {
                                id: previewFilterMouse
                                anchors.fill: parent
                                preventStealing: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: function (ev) {
                                    if (!root.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewFilterGlass.beginPress(g.x, g.y, ev.x, ev.y)
                                }
                                onPositionChanged: function (ev) {
                                    if (!pressed || !root.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewFilterGlass.updatePress(g.x, g.y, ev.x, ev.y)
                                }
                                onReleased: if (root.liquidGlass) previewFilterGlass.endPress()
                                onCanceled: if (root.liquidGlass) previewFilterGlass.endPress()
                            }
                        }

                        // Pill Liquid Glass Search bar (SF Symbol: magnifyingglass)
                        Item {
                            id: previewSearchBtn
                            anchors.left: previewFilterBtn.right
                            anchors.leftMargin: 12
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: 48

                            transform: [
                                Scale {
                                    origin.x: previewSearchBtn.width * 0.5
                                    origin.y: previewSearchBtn.height * 0.5
                                    xScale: root.liquidGlass ? previewSearchGlass.hostScaleX : (previewSearchMouse.pressed ? 0.97 : 1.0)
                                    yScale: root.liquidGlass ? previewSearchGlass.hostScaleY : (previewSearchMouse.pressed ? 0.97 : 1.0)
                                },
                                Translate {
                                    x: root.liquidGlass ? previewSearchGlass.hostTx : 0
                                    y: root.liquidGlass ? previewSearchGlass.hostTy : 0
                                }
                            ]

                            SoftShadow {
                                anchors.fill: parent
                                offsetY: 6
                                radius: 24
                                blur: 20
                                spread: 0
                                color: "#38000000"
                            }

                            LiquidGlassView {
                                id: previewSearchGlass
                                anchors.fill: parent
                                visible: root.liquidGlass
                                backdropSource: previewBackdrop
                                material: "regular"
                                dark: root.dark
                                glassAppearance: root.glassAppearance
                                cornerRadius: 24
                                capturePad: 20
                                pressScaleAmount: 0.06
                                pressTranslateAmount: 8.0
                                pressGrowPx: 8.0
                                liveCapture: root.currentStep === "glass"
                            }

                            Rectangle {
                                anchors.fill: parent
                                visible: !root.liquidGlass
                                radius: 24
                                color: root.dark ? "#cc242428" : "#d9f6f6fa"
                                border.width: 1
                                border.color: root.dark ? "#29ffffff" : "#24000000"
                                antialiasing: true
                            }

                            Row {
                                anchors.left: parent.left
                                anchors.leftMargin: 15
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8

                                Image {
                                    width: 17
                                    height: 17
                                    anchors.verticalCenter: parent.verticalCenter
                                    source: "qrc:/shared/icons/sf-search.svg"
                                    fillMode: Image.PreserveAspectFit
                                    smooth: true
                                    mipmap: true
                                    sourceSize.width: 52
                                    sourceSize.height: 52
                                    layer.enabled: !root.dark
                                    layer.smooth: true
                                    layer.effect: MultiEffect {
                                        colorization: 1.0
                                        colorizationColor: root.inkColor
                                    }
                                }

                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Search"
                                    color: root.inkColor
                                    opacity: 0.88
                                    font.family: root.fontFamily
                                    font.pixelSize: 17
                                    font.weight: Font.Normal
                                    font.letterSpacing: -0.2
                                }
                            }

                            MouseArea {
                                id: previewSearchMouse
                                anchors.fill: parent
                                preventStealing: true
                                cursorShape: Qt.PointingHandCursor
                                onPressed: function (ev) {
                                    if (!root.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewSearchGlass.beginPress(g.x, g.y, ev.x, ev.y)
                                }
                                onPositionChanged: function (ev) {
                                    if (!pressed || !root.liquidGlass) return
                                    const g = mapToItem(glassPreviewCard, ev.x, ev.y)
                                    previewSearchGlass.updatePress(g.x, g.y, ev.x, ev.y)
                                }
                                onReleased: if (root.liquidGlass) previewSearchGlass.endPress()
                                onCanceled: if (root.liquidGlass) previewSearchGlass.endPress()
                            }
                        }
                    }
                }
            }

            // Clear <-> Tinted slider capsule card + caption
            Column {
                width: parent.width
                spacing: 10

                Item {
                    width: parent.width
                    height: 60
                    enabled: root.liquidGlass
                    opacity: root.liquidGlass ? 1.0 : 0.42
                    Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                    Rectangle {
                        id: glassSliderCapsule
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 0
                        anchors.rightMargin: 0
                        height: 60
                        radius: 30
                        color: root.groupBgColor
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
                            cardBgColor: root.groupBgColor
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

                Text {
                    width: parent.width
                    leftPadding: 16
                    rightPadding: 16
                    text: "Clear is more transparent and tinted increases opacity, adding contrast to content and controls."
                    color: root.inkColor
                    opacity: 0.62
                    font.family: root.fontFamily
                    font.pixelSize: 13
                    lineHeight: 1.24
                    wrapMode: Text.WordWrap
                }
            }

        }
    }

    // --- Step 4: lyrics font + weight with a live sample ---
    Component {
        id: fontStep
        Column {
            spacing: 14

            LyricsPreview {
                width: parent.width
                height: 270
            }

            Row {
                id: fontRow
                width: parent.width
                spacing: 8
                readonly property real tileW: (width - spacing * (root.fontOptions.length - 1)) / root.fontOptions.length

                Repeater {
                    model: root.fontOptions
                    delegate: Rectangle {
                        id: fontTile
                        required property var modelData
                        readonly property bool selected: root.fontId === modelData.value
                        width: fontRow.tileW
                        height: 82
                        radius: 18
                        color: root.groupBgColor
                        border.width: selected ? 2.5 : 0
                        border.color: root.accentColor
                        scale: fontMouse.pressed ? 0.95 : 1
                        antialiasing: true
                        Behavior on scale { NumberAnimation { duration: 140 } }

                        Column {
                            anchors.centerIn: parent
                            spacing: 4
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: "Aa"
                                color: fontTile.selected ? root.accentColor : root.inkColor
                                font.family: root.resolveFont(fontTile.modelData.value)
                                font.pixelSize: 26
                                font.weight: Font.DemiBold
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: fontTile.modelData.label
                                color: root.secondaryInk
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

            // Weight: iOS segmented control
            Rectangle {
                id: segmented
                width: parent.width
                height: 40
                radius: 20
                color: root.groupBgColor
                readonly property real segW: (width - 6) / root.weightOptions.length
                readonly property int selectedIndex: {
                    for (let i = 0; i < root.weightOptions.length; ++i) {
                        if (Math.abs(root.lyricsWeight - root.weightOptions[i].value) < 50) return i
                    }
                    return 2
                }

                Rectangle {
                    x: 3 + segmented.selectedIndex * segmented.segW
                    y: 3
                    width: segmented.segW
                    height: parent.height - 6
                    radius: height / 2
                    color: root.dark ? "#5a5a5e" : "#ffffff"
                    border.width: root.dark ? 0 : 0.5
                    border.color: "#1f000000"
                    Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.OutBack; easing.overshoot: 0.8 } }
                }

                Row {
                    x: 3
                    Repeater {
                        model: root.weightOptions
                        delegate: Item {
                            id: seg
                            required property var modelData
                            width: segmented.segW
                            height: segmented.height
                            Text {
                                anchors.centerIn: parent
                                text: seg.modelData.label
                                color: root.inkColor
                                font.family: root.fontFamily
                                font.pixelSize: 14
                                font.weight: seg.modelData.value >= 700 ? Font.DemiBold : Font.Medium
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.lyricsWeight = seg.modelData.value
                            }
                        }
                    }
                }
            }
        }
    }

    // --- Step 5: lyrics & artwork effects ---
    Component {
        id: effectsStep
        Rectangle {
            height: effectsCol.implicitHeight
            radius: 26
            color: root.groupBgColor

            Column {
                id: effectsCol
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
                    onToggled: function (next) { root.lineScale = next }
                }
                SwitchItem {
                    label: "Animated covers"
                    detail: "Play motion artwork when it’s available."
                    checked: root.animatedCovers
                    onToggled: function (next) { root.animatedCovers = next }
                }
                SwitchItem {
                    label: "Immersive artwork"
                    detail: "Let the artwork extend into the background."
                    checked: root.bleedArtwork
                    onToggled: function (next) { root.bleedArtwork = next }
                }
                SwitchItem {
                    label: "Backdrop pulse"
                    detail: "Pulse the background with the music."
                    checked: root.backdropPulse
                    last: true
                    onToggled: function (next) { root.backdropPulse = next }
                }
            }
        }
    }
}
