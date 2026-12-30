import QtQuick
import QtQuick.Effects
import "../solarium"

// Bottom-right pill: Solarium Liquid Glass platter when liquidGlass is true,
// or frosted pill when liquidGlass is false.
Item {
    id: root

    required property var theme
    property Item backdropSource: null
    property string uiStyle: "macos"
    property bool liquidGlass: true
    property real windowHeight: 935
    property real tvButtonSize: Math.max(32, windowHeight * 0.034)
    property bool lyricsVisible: true
    // Off for songs without lyrics: dimmed, and it cannot be pressed.
    property bool lyricsAvailable: true
    property bool translationAvailable: false
    property bool translationButtonVisible: true
    property bool translationEnabled: false
    property bool lyricsFocused: false
    property bool translationFocused: false

    readonly property alias lyricsControl: lyricsButton
    readonly property alias translationControl: translateButton
    signal toggleLyrics()
    signal openTranslateMenu(Item anchor)

    readonly property bool isTvos: uiStyle === "tvos"
    readonly property bool isIos: uiStyle === "ios"
    readonly property real pillSize: {
        if (isTvos) return tvButtonSize
        if (isIos) return 40
        return theme.lyricsPillSize(windowHeight)
    }
    readonly property real discInset: theme.clamp(6, 0.0085 * windowHeight, 8)
    readonly property real discDiameter: Math.max(16, pillSize - discInset)
    // Apple's 28 pt symbol in its 64 pt button, the same focused or not.
    readonly property real tvGlyph: 28 / 64
    implicitWidth: pillSize * (isTvos ? 2.4 : translationButtonVisible ? 2 : 1)
    implicitHeight: pillSize
    width: implicitWidth
    height: implicitHeight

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
        pressScaleAmount: 0.08
        pressTranslateAmount: 8.0
        pressInflate: 0.0
    }

    Item {
        anchors.fill: parent

        // Translation / pronunciation button (.ios-translate-toggle)
        Item {
            id: translateButton
            visible: root.translationButtonVisible
            x: root.isTvos ? root.width / 2 : 0
            width: root.isTvos ? root.width / 2 : root.pillSize
            height: root.pillSize
            z: focusProgress > 0.01 ? 2 : 0
            property real focusProgress: root.translationFocused ? 1.0 : 0.0
            Behavior on focusProgress {
                NumberAnimation {
                    duration: 220
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                }
            }
            scale: 1.0 + (root.isTvos ? 0.08 : 0.06) * focusProgress
            transformOrigin: Item.Center

            // Apple TV focus fill: solid bright white capsule
            Rectangle {
                anchors.fill: parent
                anchors.margins: root.isTvos ? 2 : 3
                radius: height / 2
                color: "#f2f2f5"
                opacity: translateButton.focusProgress
                visible: opacity > 0.001
                antialiasing: true
            }

            Image {
                anchors.centerIn: parent
                width: root.pillSize * 0.46
                height: width * (45.626 / 63.414)
                source: "qrc:/icons/translate.svg"
                sourceSize: Qt.size(width, height)
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: (root.translationEnabled ? 1.0 : (root.translationAvailable ? 0.86 : 0.32))
                    * (1.0 - translateButton.focusProgress)
                visible: opacity > 0.001
                Behavior on opacity { NumberAnimation { duration: 160 } }
            }

            Image {
                anchors.centerIn: parent
                width: root.pillSize * 0.46
                height: width * (45.626 / 63.414)
                source: "qrc:/icons/translate.svg"
                sourceSize: Qt.size(width, height)
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: translateButton.focusProgress
                visible: opacity > 0.001
                layer.enabled: translateButton.focusProgress > 0.001
                layer.smooth: true
                layer.effect: MultiEffect {
                    colorization: 1.0
                    colorizationColor: "#121214"
                }
            }

            MouseArea {
                preventStealing: true   // keep drags on the glass, not the lyrics scroller
                anchors.fill: parent
                enabled: !root.isTvos || root.translationAvailable
                cursorShape: Qt.ArrowCursor
                onPressed: function (ev) {
                    if (!root.liquidGlass) return
                    const g = mapToItem(root.parent, ev.x, ev.y)
                    const l = mapToItem(platter.glass, ev.x, ev.y)
                    platter.glass.beginPress(g.x, g.y, l.x, l.y)
                }
                onPositionChanged: function (ev) {
                    if (!pressed || !root.liquidGlass) return
                    const g = mapToItem(root.parent, ev.x, ev.y)
                    const l = mapToItem(platter.glass, ev.x, ev.y)
                    platter.glass.updatePress(g.x, g.y, l.x, l.y)
                }
                onReleased: if (root.liquidGlass) platter.glass.endPress()
                onCanceled: if (root.liquidGlass) platter.glass.endPress()
                onClicked: if (root.translationAvailable) root.openTranslateMenu(translateButton)
            }
        }

        // Lyrics switch (.lyrics-toggle)
        Item {
            id: lyricsButton
            x: root.isTvos || !root.translationButtonVisible ? 0 : root.pillSize
            width: root.isTvos ? root.width / 2 : root.pillSize
            height: root.pillSize
            z: focusProgress > 0.01 ? 2 : 0
            property real focusProgress: root.lyricsFocused ? 1.0 : 0.0
            Behavior on focusProgress {
                NumberAnimation {
                    duration: 220
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                }
            }
            scale: 1.0 + (root.isTvos ? 0.08 : 0.06) * focusProgress
            transformOrigin: Item.Center

            // Apple TV focus fill: solid bright white capsule
            Rectangle {
                anchors.fill: parent
                anchors.margins: root.isTvos ? 2 : 3
                radius: height / 2
                color: "#f2f2f5"
                opacity: lyricsButton.focusProgress
                visible: opacity > 0.001
                antialiasing: true
            }

            // macOS/iPadOS ON state: filled white circular disc with speech-bubble cutout
            Item {
                id: glyphLayer
                anchors.fill: parent
                visible: !root.isTvos

                Image {
                    anchors.centerIn: parent
                    width: root.discDiameter * 0.54
                    height: width
                    source: "qrc:/shared/icons/lyricson.svg"
                    sourceSize: Qt.size(width, height)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: false
                }
            }

            ShaderEffectSource {
                id: glyphSource
                sourceItem: glyphLayer
                hideSource: true
                live: !root.isTvos
            }

            ShaderEffect {
                anchors.fill: parent
                visible: !root.isTvos && root.lyricsVisible && opacity > 0.001
                opacity: 1.0 - lyricsButton.focusProgress
                property var glyph: glyphSource
                vertexShader: "qrc:/shaders/lyrics_cutout.vert.qsb"
                fragmentShader: "qrc:/shaders/lyrics_cutout.frag.qsb"
                property real discRadius: root.discDiameter / Math.max(1, root.pillSize)
                property real tint: 0.80
            }

            // tvOS puts a soft disc behind the lyrics symbol inside the glass capsule.
            Rectangle {
                x: 2
                y: 2
                width: root.pillSize - 4
                height: width
                visible: root.isTvos && root.lyricsVisible && opacity > 0.001
                opacity: 1.0 - lyricsButton.focusProgress
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.42)
                antialiasing: true

                Image {
                    anchors.centerIn: parent
                    width: root.pillSize * root.tvGlyph
                    height: width
                    source: "qrc:/shared/icons/lyricson.svg"
                    sourceSize: Qt.size(width, height)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                    asynchronous: false
                    layer.enabled: root.isTvos
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        brightness: 1.0
                        colorization: 1.0
                        colorizationColor: "#ffffff"
                    }
                }
            }

            // OFF state: plain white glyph (53% on tvOS, 40% inside pill on macOS/iPadOS)
            Image {
                anchors.centerIn: parent
                width: root.pillSize * (root.isTvos ? root.tvGlyph : 0.40)
                height: width
                source: "qrc:/shared/icons/lyricsoff.svg"
                sourceSize: Qt.size(width, height)
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: (root.lyricsVisible ? 0 : root.lyricsAvailable ? 0.86 : 0.32) * (1.0 - lyricsButton.focusProgress)
                visible: opacity > 0.001

                Behavior on opacity {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
            }

            // Focused dark glyph on solid white background
            Image {
                anchors.centerIn: parent
                width: root.pillSize * (root.isTvos ? root.tvGlyph : 0.46)
                height: width
                source: root.lyricsVisible ? "qrc:/shared/icons/lyricson.svg" : "qrc:/shared/icons/lyricsoff.svg"
                sourceSize: Qt.size(width, height)
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: lyricsButton.focusProgress
                visible: opacity > 0.001
                layer.enabled: lyricsButton.focusProgress > 0.001
                layer.smooth: true
                layer.effect: MultiEffect {
                    colorization: 1.0
                    colorizationColor: "#121214"
                }
            }

            MouseArea {
                preventStealing: true   // keep drags on the glass, not the lyrics scroller
                anchors.fill: parent
                enabled: root.lyricsAvailable
                cursorShape: Qt.ArrowCursor
                onPressed: function (ev) {
                    if (!root.liquidGlass) return
                    const g = mapToItem(root.parent, ev.x, ev.y)
                    const l = mapToItem(platter.glass, ev.x, ev.y)
                    platter.glass.beginPress(g.x, g.y, l.x, l.y)
                }
                onPositionChanged: function (ev) {
                    if (!pressed || !root.liquidGlass) return
                    const g = mapToItem(root.parent, ev.x, ev.y)
                    const l = mapToItem(platter.glass, ev.x, ev.y)
                    platter.glass.updatePress(g.x, g.y, l.x, l.y)
                }
                onReleased: if (root.liquidGlass) platter.glass.endPress()
                onCanceled: if (root.liquidGlass) platter.glass.endPress()
                onClicked: root.toggleLyrics()
            }
        }

    }
}
