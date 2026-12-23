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
    property bool isAndroid: false
    property bool phoneLandscape: false
    property real barX: 0
    property real barWidth: windowWidth
    property real artworkSize: 0
    property real barCenterY: windowHeight * 0.922
    property real progressTop: windowHeight * 0.72
    property real windowWidth: 430
    property real windowHeight: 932
    property string deviceLabel: isAndroid ? "Android" : "Mac"

    opacity: (!phoneLandscape && controlsIdle) ? 0.0 : 1.0
    Behavior on opacity {
        NumberAnimation { duration: 300; easing.type: Easing.InOutQuad }
    }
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
        : Math.min(windowHeight * 0.922 - 20, windowHeight - 58)
    readonly property real labelY: Math.min(windowHeight * 0.958 - 8, windowHeight - 22)
    readonly property real lyricsIconSize: phoneLandscape
        ? Math.max(32, artworkSize * 0.085)
        : Math.min(36, iosCluster * 0.092)
    readonly property real auxIconSize: phoneLandscape
        ? Math.max(20, artworkSize * 0.055)
        : (iosCluster * 0.056)

    // Standalone TTML translation / pronunciation toggle above the progress bar
    // Transparent background, crisp white outline icon matching Apple Music iOS style.
    // left-aligned with the progress bar / lyrics inset).
    Item {
        id: iosTranslateButton
        visible: root.lyricsVisible && root.translationAvailable
        x: root.phoneLandscape
            ? Math.round(root.barX)
            : Math.round(root.windowWidth * 0.085)
        y: Math.round(root.progressTop - (root.phoneLandscape ? 44 : 52))
        width: 38
        height: 38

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
            onClicked: root.openTranslateMenu(iosTranslateButton)
        }
    }

    // Left: Lyrics toggle (transparent circular button with white cutout disc when ON)
    Item {
        id: lyricsButton
        x: root.phoneLandscape
            ? Math.round(root.barX + root.barWidth / 6 - root.buttonSize / 2)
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
            // Same brightness as the AirPlay and queue icons (0.6).
            property real tint: 0.6
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        Image {
            anchors.centerIn: parent
            width: root.lyricsIconSize * 0.64
            height: width
            source: "qrc:/shared/icons/lyricsoff.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            visible: !root.lyricsVisible
            opacity: root.lyricsAvailable ? 0.6 : 0.24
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
            enabled: root.lyricsAvailable
            onClicked: root.toggleLyrics()
        }
    }

    // Center: AirPlay / Audio Output
    AirplayButton {
        id: airplayButton
        x: root.phoneLandscape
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

    // External output device label
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.round(root.labelY)
        text: root.deviceLabel
        color: Qt.rgba(1, 1, 1, 0.56)
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.clamp(11.5, root.windowWidth * 0.031, 13)
        font.weight: Font.DemiBold
        visible: !root.phoneLandscape && text.length > 0
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(
            Math.max(1, Math.ceil(width * Screen.devicePixelRatio * appSettings.uiScale)),
            Math.max(1, Math.ceil(height * Screen.devicePixelRatio * appSettings.uiScale)))
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    // Right: Playing Next / Queue
    Item {
        id: queueButton
        x: root.phoneLandscape
            ? Math.round(root.barX + root.barWidth * 5 / 6 - root.buttonSize / 2)
            : Math.round(root.windowWidth * 0.5 + root.iosCluster * 0.289 - 20)
        y: Math.round(root.buttonY)
        width: root.buttonSize
        height: root.buttonSize

        Image {
            anchors.centerIn: parent
            width: root.auxIconSize
            height: width * (28.736 / 38.911)
            source: "qrc:/icons/ios-queue.svg"
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: 0.6
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }
    }
}
