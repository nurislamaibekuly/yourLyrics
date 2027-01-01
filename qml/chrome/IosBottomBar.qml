pragma ComponentBehavior: Bound

import QtQuick

// iOS portrait bottom action bar: Lyrics toggle (left), AirPlay (center),
// and Playing Next / Queue (right), matching Apple Music iOS.
Item {
    id: root

    required property var theme
    property bool lyricsVisible: true
    property bool lyricsAvailable: true
    property bool translationAvailable: false
    property bool translationEnabled: false
    property bool controlsIdle: false
    property bool phoneLandscape: false
    property real barX: 0
    property real barWidth: windowWidth
    property real phoneUnit: 1
    property real barCenterY: windowHeight * 0.922
    property real progressTop: windowHeight * 0.72
    property real windowWidth: 430
    property real windowHeight: 932

    // How far the player's controls are showing, and how far they have dropped.
    property real shown: 1
    property real drop: 0
    // The translation button floats over the lyrics: it fades on its own time and stays put.
    property real floating: shown
    opacity: phoneLandscape ? 1.0 : shown
    transform: Translate { y: root.drop }
    enabled: opacity > 0.01

    signal toggleLyrics()
    signal openTranslateMenu(Item anchor)
    // Without it the AirPlay icon is only there for looks.
    property bool sourcesSupported: false
    signal openSources(Item anchor)
    signal sourcesHovered()

    readonly property real iosCluster: Math.min(windowWidth, 460)
    readonly property real buttonSize: phoneLandscape ? Math.max(40, lyricsIconSize) : 40
    readonly property real buttonY: phoneLandscape
        ? (barCenterY - buttonSize / 2)
        : Math.min(windowHeight * 0.923 - 20, windowHeight - 58)
    readonly property real lyricsIconSize: phoneLandscape
        ? Math.max(28, 32 * phoneUnit)
        : Math.min(36, iosCluster * 0.092)
    readonly property real auxIconSize: phoneLandscape
        ? Math.max(18, 20 * phoneUnit)
        : (iosCluster * 0.05)

    // Standalone TTML translation / pronunciation toggle above the progress bar
    // Transparent background, crisp white outline icon matching Apple Music iOS style.
    // left-aligned with the progress bar / lyrics inset).
    Item {
        id: iosTranslateButton
        visible: root.lyricsVisible && root.translationAvailable
        x: root.phoneLandscape
            // Apple has no such button here; ours joins the footer, clear of the lyrics.
            ? Math.round(root.barX + root.barWidth * 0.25 + 8.5 * root.phoneUnit - width / 2)
            : Math.round(root.windowWidth * 0.085)
        y: Math.round(root.phoneLandscape ? root.barCenterY - height / 2 : root.progressTop - 52)
        width: root.phoneLandscape ? Math.round(38 * Math.max(1, root.phoneUnit)) : 38
        height: width
        opacity: root.phoneLandscape ? 1.0 : root.shown > 0.001 ? Math.min(1, root.floating / root.shown) : 0
        transform: Translate { y: root.phoneLandscape ? 0 : -root.drop }

        Image {
            anchors.centerIn: parent
            width: parent.width * 0.56
            height: width * (45.626 / 63.414)
            source: "qrc:/icons/translate.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: root.translationEnabled ? 1.0 : 0.86
            Behavior on opacity { NumberAnimation { duration: 180 } }
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        MouseArea {
            anchors.fill: parent
            // At least 48 to the finger, however small the picture.
            anchors.margins: -Math.max(0, (48 - parent.width) / 2)
            hoverEnabled: true // or the line under it lights up
            onClicked: root.openTranslateMenu(iosTranslateButton)
        }
    }

    // Left: Lyrics toggle (transparent circular button with white cutout disc when ON)
    Item {
        id: lyricsButton
        x: root.phoneLandscape
            ? Math.round(root.barX + 17 * root.phoneUnit - root.buttonSize / 2)
            // In the middle when it is on its own.
            : !appSettings.airplayShown && !appSettings.queueShown ? Math.round(root.windowWidth * 0.5 - 20)
            : Math.round(root.windowWidth * 0.5 - root.iosCluster * 0.286 - 20)
        y: Math.round(root.buttonY)
        width: root.buttonSize
        height: root.buttonSize

        Item {
            id: glyphLayer
            anchors.centerIn: parent
            width: root.lyricsIconSize
            height: root.lyricsIconSize

            Image {
                anchors.centerIn: parent
                width: parent.width * 0.62
                height: width
                source: "qrc:/shared/icons/lyricson.svg"
                fillMode: Image.PreserveAspectFit
                smooth: true
                asynchronous: false
            }
        }

        ShaderEffectSource {
            id: glyphSource
            sourceItem: glyphLayer
            hideSource: true
            live: true
        }

        ShaderEffect {
            anchors.centerIn: parent
            width: root.lyricsIconSize
            height: root.lyricsIconSize
            visible: root.lyricsVisible
            property var glyph: glyphSource
            vertexShader: "qrc:/shaders/lyrics_cutout.vert.qsb"
            fragmentShader: "qrc:/shaders/lyrics_cutout.frag.qsb"
            property real discRadius: 1.0
            // Same brightness as the AirPlay and queue icons.
            property real tint: 0.45
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        Image {
            anchors.centerIn: parent
            width: root.lyricsIconSize * (root.phoneLandscape ? 0.64 : 0.6)
            height: width
            source: "qrc:/shared/icons/lyricsoff.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            visible: !root.lyricsVisible
            opacity: root.lyricsAvailable ? 0.45 : 0.18
            Behavior on opacity { NumberAnimation { duration: 180 } }
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        MouseArea {
            anchors.fill: parent
            anchors.margins: -Math.max(0, (48 - parent.width) / 2)
            enabled: root.lyricsAvailable
            onClicked: root.toggleLyrics()
        }
    }

    // Center: AirPlay / Audio Output. On the right when the queue button is hidden.
    AirplayButton {
        id: airplayButton
        visible: appSettings.airplayShown
        x: !appSettings.queueShown ? queueButton.x
            : root.phoneLandscape
            ? Math.round(root.barX + root.barWidth * 0.5 - root.buttonSize / 2)
            : Math.round(root.windowWidth * 0.5 - 20)
        y: Math.round(root.buttonY)
        width: root.buttonSize
        height: root.buttonSize
        iconSize: root.auxIconSize
        sourcesSupported: root.sourcesSupported
        onSourcesHovered: root.sourcesHovered()
        onOpenSources: root.openSources(airplayButton)
    }

    // Right: Playing Next / Queue
    Item {
        id: queueButton
        visible: appSettings.queueShown
        x: root.phoneLandscape
            ? Math.round(root.barX + root.barWidth - 17 * root.phoneUnit - root.buttonSize / 2)
            : Math.round(root.windowWidth * 0.5 + root.iosCluster * 0.289 - 20)
        y: Math.round(root.buttonY)
        width: root.buttonSize
        height: root.buttonSize

        Image {
            anchors.centerIn: parent
            width: root.auxIconSize * (root.phoneLandscape ? 1 : 1.04)
            height: width * (28.736 / 38.911)
            source: "qrc:/icons/ios-queue.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: 0.45
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }
    }
}
