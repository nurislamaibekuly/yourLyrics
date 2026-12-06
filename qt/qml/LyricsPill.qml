import QtQuick
import QtQuick.Effects

// Bottom-right glass pill: translation/pronunciation toggle plus the lyrics
// show-hide switch. The ON state mirrors the Electron design where the glyph
// is a hole in a filled disc, so the artwork stays visible through it.
Item {
    id: root

    required property var theme
    property real windowHeight: 935
    property bool lyricsVisible: true
    property bool translationEnabled: false

    signal toggleLyrics()

    readonly property real pillSize: theme.lyricsPillSize(windowHeight)

    implicitWidth: pillSize * 2
    implicitHeight: pillSize
    width: implicitWidth
    height: implicitHeight

    Rectangle {
        id: glass
        anchors.fill: parent
        radius: height / 2
        color: "#24ffffff"
        border.width: 1
        border.color: "#18ffffff"
        antialiasing: true

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowBlur: 0.55
            shadowOpacity: 0.30
            shadowVerticalOffset: 10
            shadowScale: 1.01
        }
    }

    Row {
        anchors.fill: parent

        // Translation / pronunciation entry point. The Qt port has no
        // translation data yet, so this only carries the interaction state.
        Item {
            id: translateButton
            width: root.pillSize
            height: root.pillSize

            Rectangle {
                anchors.centerIn: parent
                width: parent.width - 7
                height: width
                radius: width / 2
                color: root.translationEnabled ? "#2effffff"
                      : translateMouse.containsMouse ? "#1cffffff" : "transparent"

                Behavior on color { ColorAnimation { duration: 160 } }
            }

            Image {
                anchors.centerIn: parent
                width: root.pillSize * 0.46
                height: width * (41.676 / 44.281)
                source: "qrc:/icons/translate.svg"
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: root.translationEnabled ? 1.0
                       : translateMouse.containsMouse ? 0.95 : 0.78
            }

            MouseArea {
                id: translateMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.ArrowCursor
                onClicked: root.translationEnabled = !root.translationEnabled
            }
        }

        // Lyrics switch.
        Item {
            id: lyricsButton
            width: root.pillSize
            height: root.pillSize

            // The icon is rasterised by ShaderEffectSource so the shader can
            // draw circle-minus-glyph: a filled disc with a transparent lyric
            // bubble. Off uses the plain white glyph instead.
            Item {
                id: glyphLayer
                anchors.fill: parent

                Image {
                    anchors.centerIn: parent
                    width: root.pillSize * 0.54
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
                anchors.fill: parent
                visible: root.lyricsVisible
                property var glyph: glyphSource
                vertexShader: "qrc:/shaders/lyrics_cutout.vert.qsb"
                fragmentShader: "qrc:/shaders/lyrics_cutout.frag.qsb"
                property real discRadius: 0.80
                property real tint: 0.80
            }

            Image {
                anchors.centerIn: parent
                width: root.pillSize * 0.54
                height: width
                source: "qrc:/shared/icons/lyricsoff.svg"
                fillMode: Image.PreserveAspectFit
                smooth: true
                opacity: root.lyricsVisible ? 0 : 0.88

                Behavior on opacity {
                    NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                }
            }

            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.ArrowCursor
                onClicked: root.toggleLyrics()
            }
        }
    }
}
