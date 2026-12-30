pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import YourLyrics 1.0
import "../lyrics"

// Example lyrics played through the player's own LyricsColumn (fill, emphasis,
// plus-lighter blend, spring stagger, line blur and scale) on a separate engine,
// over the live backdrop. Used by the Hello setup and Settings.
Item {
    id: root

    required property var theme
    property Item backdropSource: null
    property bool running: visible
    property string fontFamily: theme.fontFamily
    property int fontWeight: appSettings.lyricsWeight
    property bool lineBlur: appSettings.lineBlur
    property bool lineScale: appSettings.lineScale
    property real radius: 26
    // Only the lyrics, laid out like the player's: for a host with its own window and backdrop.
    property bool bare: false
    property string uiStyle: "ios"
    property real windowWidth: width
    property real clock: 0

    // Example word-timed TTML for the lyrics preview (original text).
    readonly property var exampleText: [
        "Every word lands right on time",
        "Lighting up as the music plays",
        "Sing along, the night is ours",
        "Every line is yours to keep"
    ]
    // Words held past a second get the renderer's emphasis (glow, lift, stagger).
    readonly property var heldWords: ({ "time": 1.4, "plays": 1.5, "night": 1.1, "ours": 1.6, "keep": 1.8 })
    readonly property real exampleLoop: exampleTtml.loop
    readonly property var exampleTtml: {
        const fmt = function (t) { return t.toFixed(3) }
        let t = 0.6
        let body = ""
        for (const line of exampleText) {
            const words = line.split(" ")
            const lineStart = t
            let spans = []
            for (const w of words) {
                const held = heldWords[w.replace(/[^A-Za-z]/g, "").toLowerCase()]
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
    readonly property var exampleLines: lyricsEngine.parseLyricsText(exampleTtml.ttml, "ttml")

    LyricsSpringEngine {
        id: previewEngine
        lineBlur: root.lineBlur
        lineScale: root.lineScale
        enhancedLineContrast: root.bare ? !column.oldMacLook && (appSettings.oldMacLyrics || appSettings.enhancedLineContrast)
            : appSettings.enhancedLineContrast
        lineFadeTransition: appSettings.lineFadeTransition
        // Setup shows styles that aren't in use yet, so the current one's switches don't count.
        fadeCompletedLines: root.bare ? column.oldMacLook || (!appSettings.oldMacLyrics && appSettings.fadeCompletedLines)
            : appSettings.fadeCompletedLines
        accelerateFill: appSettings.accelerateFill
    }

    // Stand-in for playerBackend: the example TTML on a looping clock.
    QtObject {
        id: previewPlayer
        readonly property var lyrics: root.exampleLines
        readonly property bool playing: root.running
        readonly property bool lyricsLoading: false
        readonly property real position: root.clock
        function livePosition() { return root.clock }
        function seek(t) { root.clock = Math.max(0, t) }
    }

    QtObject {
        id: previewTheme
        readonly property string fontFamily: root.fontFamily
        readonly property string arabicFontFamily: root.theme && root.theme.arabicFontFamily ? root.theme.arabicFontFamily : fontFamily
        readonly property real lyricsLineHeight: root.theme && root.theme.lyricsLineHeight ? root.theme.lyricsLineHeight : 1.2
        readonly property real lyricsWidthCoefficient: root.theme && root.theme.lyricsWidthCoefficient ? root.theme.lyricsWidthCoefficient : 1.0
    }

    FrameAnimation {
        running: root.running
        onTriggered: root.clock = (root.clock + frameTime) % root.exampleLoop
    }

    SmoothRect {
        id: lpMask
        anchors.fill: parent
        radius: root.radius
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    Item {
        anchors.fill: parent
        layer.enabled: !root.bare
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: lpMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        Rectangle {
            anchors.fill: parent
            visible: !root.bare
            gradient: Gradient {
                GradientStop { position: 0; color: "#3b2a5c" }
                GradientStop { position: 1; color: "#1d2c4a" }
            }
        }

        ShaderEffectSource {
            anchors.fill: parent
            visible: !root.bare && root.backdropSource !== null
            sourceItem: root.backdropSource
            live: true
            hideSource: false
        }

        LyricsColumn {
            id: column
            oldMacLook: root.bare ? root.uiStyle === "macos_old" : appSettings.oldMacLyrics
            x: root.bare ? 0 : 22
            y: root.bare ? 0 : 18
            width: parent.width - 2 * x
            height: parent.height - y
            uiStyle: root.uiStyle
            shareOnHold: !root.bare
            // No player controls under the card: keep the lower fade open.
            controlsIdle: true
            nowPlaying: previewPlayer
            theme: previewTheme
            engine: previewEngine
            windowWidth: root.bare ? root.windowWidth : width
            windowHeight: height
            fontWeight: root.fontWeight
            useLineBlur: root.lineBlur
            enabled: !root.bare
        }
    }
}
