pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../chrome"
import "../solarium"

// The player in miniature, shown beside the Hello setup: a window, tablet, phone or TV
// that takes on each choice as it is made. It has the app's own backdrop and lyrics,
// with a bundled photo for a cover.
Item {
    id: root

    required property var theme
    property string uiStyle: "macos"
    property bool dark: true
    property bool liquidGlass: true
    property real glassAppearance: 0.5
    property string fontFamily: theme.fontFamily
    property int fontWeight: 700
    property bool lineBlur: true
    property bool lineScale: false
    property bool animatedCovers: false
    property bool bleedArtwork: true
    property bool backdropPulse: true
    // Opens a menu over the player, for the menu's own look.
    property bool showMenu: false
    // Lets the backdrop beat, for the pulse setting.
    property bool showPulse: false
    property bool running: visible
    property string artwork: "qrc:/shared/preview/rainbow.jpg"
    // The music apps on the edge of the device: all of them, or just the one followed.
    property bool showApps: false
    property var apps: []
    property string app: ""
    // The colours of its cover, for the page behind it.
    readonly property Item colours: miniBackdrop

    readonly property bool canBleed: uiStyle === "macos" || uiStyle === "macos_old" || uiStyle === "ipados" || uiStyle === "tvos"
    readonly property bool bleeding: bleedArtwork && canBleed

    // Each layout in its own pixels; everything below is a share of its width.
    readonly property var layouts: ({
        macos: { w: 1200, h: 750, art: bleeding ? [0, 0, 600] : [135, 105, 350], title: bleeding ? [66, 512, 385] : [135, 484, 350],
                 bar: bleeding ? [66, 580, 385] : [135, 552, 350], keys: bleeding ? 622 : 594, lyrics: [582, 0, 540, 750], size: 20,
                 radius: 26, bezel: 0, artRadius: 12, controls: 1 },
        macos_old: { w: 1200, h: 750, art: bleeding ? [0, 0, 585] : [144, 189, 372], title: [164, 612, 332], bar: [164, 600, 332], keys: 672,
                     lyrics: [620, 0, 540, 750], size: 19, radius: 26, bezel: 0, artRadius: 12, controls: 1, centred: true, idle: true },
        ipados: { w: 1080, h: 790, art: bleeding ? [0, 0, 560] : [85, 120, 360], title: bleeding ? [60, 545, 390] : [85, 512, 360],
                  bar: bleeding ? [60, 615, 390] : [85, 582, 360], keys: bleeding ? 660 : 627, lyrics: [545, 0, 470, 790], size: 20,
                  radius: 44, bezel: 22, artRadius: 14, controls: 1 },
        ios: { w: 390, h: 824, art: [24, 58, 58], title: [94, 66, 220], bar: [24, 690, 342], keys: 728, lyrics: [24, 132, 342, 540],
               size: 16, radius: 52, bezel: 10, artRadius: 8, controls: 1 },
        tvos: { w: 1600, h: 900, art: bleeding ? [0, 0, 702] : [190, 165, 480], title: [190, 676, 480], bar: [190, 772, 480], keys: 800, lyrics: [800, 0, 680, 900],
                size: 30, radius: 18, bezel: 14, artRadius: 18, controls: 0 }
    })
    readonly property var layout: layouts[uiStyle] || layouts.macos

    component Glide: NumberAnimation { duration: 680; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.3, 1, 0.3, 1, 1, 1] }

    property real aspect: layout.w / layout.h
    property real artX: layout.art[0] / layout.w
    property real artY: layout.art[1] / layout.w
    property real artSize: layout.art[2] / layout.w
    property real artRadius: (bleeding ? 0 : layout.artRadius) / layout.w
    property real melt: bleeding ? 1 : 0
    property real titleX: layout.title[0] / layout.w
    property real titleY: layout.title[1] / layout.w
    property real titleW: layout.title[2] / layout.w
    property real titleSize: layout.size / layout.w
    property real barX: layout.bar[0] / layout.w
    property real barY: layout.bar[1] / layout.w
    property real barW: layout.bar[2] / layout.w
    property real keysY: layout.keys / layout.w
    property real controls: layout.controls
    // macOS 15 shows the title where the buttons would be until the pointer moves.
    property real keysShown: layout.idle ? 0 : 1
    property real bezel: layout.bezel / layout.w
    property real cornerRadius: layout.radius / layout.w
    property real stand: uiStyle === "tvos" ? 1 : 0
    Behavior on aspect { Glide {} }
    Behavior on artX { Glide {} }
    Behavior on artY { Glide {} }
    Behavior on artSize { Glide {} }
    Behavior on artRadius { Glide {} }
    Behavior on melt { Glide {} }
    Behavior on titleX { Glide {} }
    Behavior on titleY { Glide {} }
    Behavior on titleW { Glide {} }
    Behavior on titleSize { Glide {} }
    Behavior on barX { Glide {} }
    Behavior on barY { Glide {} }
    Behavior on barW { Glide {} }
    Behavior on keysY { Glide {} }
    Behavior on controls { Glide {} }
    Behavior on keysShown { Glide {} }
    Behavior on bezel { Glide {} }
    Behavior on cornerRadius { Glide {} }
    Behavior on stand { Glide {} }

    // The lyrics are laid out anew for each layout, so they step out while it changes.
    property string lyricsStyle: "macos"
    readonly property var lyricsLayout: layouts[lyricsStyle] || layouts.macos
    property real lyricsShown: 1
    Component.onCompleted: lyricsStyle = uiStyle
    onUiStyleChanged: if (lyricsStyle !== uiStyle) lyricsSwap.restart()
    SequentialAnimation {
        id: lyricsSwap
        NumberAnimation { target: root; property: "lyricsShown"; to: 0; duration: 130; easing.type: Easing.OutQuad }
        ScriptAction { script: root.lyricsStyle = root.uiStyle }
        PauseAnimation { duration: 230 }
        NumberAnimation { target: root; property: "lyricsShown"; to: 1; duration: 420; easing.type: Easing.OutCubic }
    }

    // The player's own pulse (LoudnessTap::step) on a made-up bass line: the colours inside
    // the backdrop swell with each note and sink back slowly. The picture itself stays put.
    QtObject {
        id: bass
        property real spectrumScale: 1
        property real contrastBoost: 1
        property real saturationBoost: 0

        readonly property var notes: [0.64, 0.5, 0.58, 0.5]
        property real clock: 0
        property int note: -1
        property real level: 0
        property real smoothed: 0

        function step(dt, playing) {
            const frames = dt * 60
            level *= Math.pow(0.98, frames)
            if (playing) {
                clock += dt
                const now = Math.floor(clock / 0.68)
                if (now !== note) {
                    note = now
                    level = Math.max(level, notes[now % notes.length])
                }
            }
            smoothed += (level - smoothed) * (1 - Math.pow(0.8, frames))
            const x = smoothed
            const power = x * x * x * (x * (x * 6 - 15) + 10)
            spectrumScale = 1 + power * power * 0.33
            contrastBoost = 1 + power * 0.076
            saturationBoost = power * 0.166
        }
    }
    FrameAnimation {
        readonly property bool playing: root.showPulse && root.backdropPulse
        running: root.running && (playing || bass.smoothed > 0.01)
        onTriggered: bass.step(Math.min(frameTime, 0.1), playing)
    }

    // Stand-in for playerBackend, for the backdrop.
    QtObject {
        id: song
        readonly property string artwork: root.artwork
        readonly property bool artworkPending: false
        readonly property bool playing: root.running
        readonly property var lyrics: [1]
    }

    Item {
        id: device
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -root.stand * height * 0.03
        height: Math.min(root.height * (1 - 0.08 * root.stand), root.width / root.aspect)
        width: height * root.aspect
        readonly property real edge: root.bezel * width
        readonly property real radius: root.cornerRadius * width

        SoftShadow {
            anchors.fill: parent
            offsetY: 18
            radius: device.radius
            blur: 50
            color: root.dark ? "#80000000" : "#47000000"
        }

        // TV foot
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.bottom
            anchors.topMargin: 5
            width: parent.width * 0.26
            height: Math.max(3, parent.width * 0.009)
            radius: height / 2
            color: "#1b1b1d"
            opacity: root.stand
            visible: opacity > 0.01
        }

        SmoothRect {
            anchors.fill: parent
            radius: device.radius
            color: "#0b0b0c"
            antialiasing: true
        }

        Item {
            id: screenArea
            anchors.fill: parent
            anchors.margins: device.edge

            SmoothRect {
                id: screenMask
                anchors.fill: parent
                radius: Math.max(0, device.radius - device.edge)
                visible: false
                layer.enabled: true
                layer.smooth: true
            }

            Item {
                id: screen
                anchors.fill: parent
                readonly property real k: width
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: screenMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                // One size for good: only its scale follows the screen, so its textures
                // aren't made again on every frame of a change.
                Backdrop {
                    id: miniBackdrop
                    width: 640
                    height: 480
                    transformOrigin: Item.Center
                    anchors.centerIn: parent
                    scale: Math.max(screen.width / width, screen.height / height)
                    nowPlaying: song
                    theme: root.theme
                    uiStyle: root.uiStyle === "macos_old" ? "macos_old" : "macos"
                    drivesLoudness: false
                    pulse: bass
                    visible: root.visible
                }
                Rectangle {
                    anchors.fill: parent
                    color: "#000000"
                    opacity: 0.12
                }

                // Cover: rounded in its place, or melting into the backdrop.
                Item {
                    id: cover
                    x: root.artX * screen.k
                    y: root.artY * screen.k
                    width: root.artSize * screen.k
                    height: width
                    layer.enabled: true
                    layer.smooth: true
                    layer.effect: ShaderEffect {
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/artwork_mask.frag.qsb"
                        property vector2d size: Qt.vector2d(Math.max(1, cover.width), Math.max(1, cover.height))
                        property real radius: root.artRadius * screen.k
                        property real bleedProgress: root.melt
                        property real fadeX: root.melt
                        property real fadeStart: 0
                    }

                    Image {
                        id: photo
                        width: parent.width
                        height: parent.height
                        source: root.artwork
                        sourceSize: Qt.size(737, 832)
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                        property real drift: 0
                        scale: 1 + 0.16 * drift
                        transformOrigin: Item.Bottom

                        SequentialAnimation {
                            running: root.running && root.animatedCovers
                            loops: Animation.Infinite
                            onRunningChanged: if (!running) driftRest.start()
                            NumberAnimation { target: photo; property: "drift"; to: 1; duration: 3600; easing.type: Easing.InOutSine }
                            NumberAnimation { target: photo; property: "drift"; to: 0; duration: 3600; easing.type: Easing.InOutSine }
                        }
                        NumberAnimation { id: driftRest; target: photo; property: "drift"; to: 0; duration: 500; easing.type: Easing.OutCubic }
                    }
                }

                Column {
                    x: root.titleX * screen.k
                    y: root.titleY * screen.k
                    width: root.titleW * screen.k
                    // Steps out with the lyrics, or it would slide across the cover.
                    opacity: root.lyricsShown
                    readonly property real size: Math.max(1, root.titleSize * screen.k)
                    Text {
                        width: parent.width
                        text: "Every Word"
                        horizontalAlignment: root.layout.centred ? Text.AlignHCenter : Text.AlignLeft
                        color: "#ffffff"
                        font.family: root.theme.fontFamily
                        font.pixelSize: Math.max(1, parent.size)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: "yourLyrics"
                        horizontalAlignment: root.layout.centred ? Text.AlignHCenter : Text.AlignLeft
                        color: "#80ffffff"
                        layer.enabled: true
                        layer.smooth: true
                        layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * 4)), Math.max(1, Math.ceil(height * 4)))
                        layer.effect: BlendEffect {}
                        font.family: root.theme.fontFamily
                        font.pixelSize: Math.max(1, parent.size)
                        elide: Text.ElideRight
                    }
                }

                Item {
                    id: controlBar
                    x: root.barX * screen.k
                    y: root.barY * screen.k
                    width: root.barW * screen.k
                    opacity: root.controls
                    visible: opacity > 0.01

                    Rectangle {
                        width: parent.width
                        height: Math.max(2, parent.width * 0.014)
                        radius: height / 2
                        color: "#47ffffff"
                        Rectangle {
                            width: parent.width * 0.36
                            height: parent.height
                            radius: parent.radius
                            color: "#e6ffffff"
                        }
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (root.keysY - root.barY) * screen.k
                        opacity: root.keysShown
                        spacing: controlBar.width * 0.12
                        Repeater {
                            model: ["skip-arrow", "pause", "skip-arrow"]
                            Item {
                                id: key
                                required property string modelData
                                required property int index
                                readonly property bool skip: modelData === "skip-arrow"
                                width: controlBar.width * (skip ? 0.13 : 0.1)
                                height: controlBar.width * 0.1
                                rotation: index === 0 ? 180 : 0
                                Repeater {
                                    model: key.skip ? 2 : 1
                                    Image {
                                        required property int index
                                        x: index * key.width / 2
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: key.skip ? key.width / 2 : key.width
                                        height: key.skip ? key.height * 0.72 : key.height
                                        source: "qrc:/icons/" + key.modelData + ".svg"
                                        sourceSize: Qt.size(96, 96)
                                        fillMode: Image.PreserveAspectFit
                                        smooth: true
                                        mipmap: true
                                    }
                                }
                            }
                        }
                    }
                }

                LyricsPreview {
                    id: lyrics
                    readonly property var place: root.lyricsLayout.lyrics
                    readonly property real k: screen.k / root.lyricsLayout.w
                    x: place[0] * k
                    y: place[1] * k
                    width: place[2]
                    height: place[3]
                    transformOrigin: Item.TopLeft
                    scale: k
                    opacity: root.lyricsShown
                    bare: true
                    uiStyle: root.lyricsStyle
                    windowWidth: root.lyricsLayout.w
                    theme: root.theme
                    running: root.running
                    fontFamily: root.fontFamily
                    fontWeight: root.fontWeight
                    lineBlur: root.lineBlur
                    lineScale: root.lineScale
                }
            }

            // A menu in the chosen look, over the busiest part of the picture.
            Item {
                id: menu
                readonly property real unit: Math.min(Math.max(0.62, Math.min(1.5, root.height / 380)), parent.width * (root.uiStyle === "ios" ? 0.88 : 0.56) / 226)
                property real shown: root.showMenu ? 1 : 0
                Behavior on shown { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
                width: 226 * unit
                height: rows.height + 16 * unit
                x: root.uiStyle === "ios" ? (parent.width - width) / 2 : parent.width * 0.2
                y: (parent.height - height) * 0.42
                opacity: shown
                visible: shown > 0.01
                scale: 0.86 + 0.14 * shown
                transformOrigin: Item.Bottom

                SoftShadow {
                    anchors.fill: parent
                    offsetY: 8
                    radius: 24 * menu.unit
                    blur: 30
                    color: "#40000000"
                }
                LiquidGlassView {
                    anchors.fill: parent
                    visible: root.liquidGlass
                    backdropSource: screen
                    material: "regular"
                    dark: root.dark
                    glassAppearance: root.glassAppearance
                    cornerRadius: 24 * menu.unit
                    capturePad: 20
                    liveCapture: menu.visible
                }
                SmoothRect {
                    anchors.fill: parent
                    visible: !root.liquidGlass
                    radius: 24 * menu.unit
                    color: root.dark ? "#e6242428" : "#ebf6f6fa"
                }
                Column {
                    id: rows
                    y: 8 * menu.unit
                    width: parent.width
                    Repeater {
                        model: [ { icon: "sym-lyrics", label: "Lyrics & Artwork" }, { icon: "sf-sparkle", label: "Share Lyrics" },
                                 { icon: "sym-appearance", label: "Settings" } ]
                        Item {
                            id: menuRow
                            required property var modelData
                            width: rows.width
                            height: 42 * menu.unit
                            readonly property color ink: root.dark ? "#ffffff" : "#000000"
                            Image {
                                x: 18 * menu.unit
                                anchors.verticalCenter: parent.verticalCenter
                                width: 19 * menu.unit
                                height: width
                                source: "qrc:/icons/" + menuRow.modelData.icon + ".png"
                                fillMode: Image.PreserveAspectFit
                                smooth: true
                                mipmap: true
                                layer.enabled: true
                                layer.smooth: true
                                layer.textureSize: Qt.size(width * 3, height * 3)
                                layer.effect: MultiEffect { brightness: root.dark ? 0 : -1 }
                            }
                            Text {
                                x: 50 * menu.unit
                                anchors.verticalCenter: parent.verticalCenter
                                text: menuRow.modelData.label
                                color: menuRow.ink
                                font.family: root.theme.fontFamily
                                font.pixelSize: 16 * menu.unit
                                font.letterSpacing: -0.2
                            }
                        }
                    }
                }
            }
        }

        Row {
            id: appRow
            readonly property real size: Math.max(40, Math.min(76, root.height * 0.13, root.width * 0.12))
            anchors.horizontalCenter: parent.horizontalCenter
            y: parent.height - size * 0.62
            z: 2
            Repeater {
                // Compared as text, so a new song in an app doesn't make them all anew.
                model: root.apps.join("\n").split("\n").filter(id => id.length > 0)
                Item {
                    id: appSlot
                    required property string modelData
                    property real shown: root.showApps && (root.app === "" || root.app === modelData) ? 1 : 0
                    Behavior on shown { NumberAnimation { duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
                    width: appRow.size * 1.12 * shown
                    height: appRow.size
                    opacity: shown
                    visible: shown > 0.01
                    AppPicture {
                        anchors.centerIn: parent
                        width: appRow.size
                        height: width
                        scale: 0.6 + 0.4 * appSlot.shown
                        app: appSlot.modelData
                    }
                }
            }
        }

        // Hairline around the glass
        SmoothRect {
            anchors.fill: parent
            radius: device.radius
            color: "transparent"
            border.width: 1
            border.color: "#2effffff"
            antialiasing: true
        }
    }
}
