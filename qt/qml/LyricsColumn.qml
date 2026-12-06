pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

// Placeholder lyrics view for the Qt port. It reads the mock now-playing
// model's timed lines and does the presentation work only: active-line
// highlight, distance blur, the soft top/bottom fade and the scroll that keeps
// the current phrase around 43.5% of the window height.
//
// There is deliberately no parser, word timing or lyrics engine here yet.
Item {
    id: root

    required property var nowPlaying
    required property var theme
    property real windowWidth: 1335
    property real windowHeight: 935

    readonly property var lines: nowPlaying.lyrics
    readonly property int activeIndex: indexAtPosition(nowPlaying.position)

    // The Electron view sizes lyric text against the window: min(5vh, 3.843vw).
    readonly property real fontSize: Math.max(18,
        Math.min(windowHeight * theme.lyricsFontHeightRatio,
                 windowWidth * theme.lyricsFontWidthRatio))
    readonly property real lineSpacing: Math.max(25, fontSize * 0.735)
    // --lyrics-anchor-ratio: 0.435, measured from the window, while this item
    // starts below the titlebar.
    readonly property real anchorCenter: Math.max(80,
        windowHeight * 0.435 - theme.titlebarHeight)

    function indexAtPosition(position) {
        const count = lines ? lines.length : 0
        if (count === 0)
            return -1
        const seconds = Number(position) || 0
        let active = 0
        for (let i = 0; i < count; ++i) {
            const start = Number(lines[i].time) || 0
            if (start <= seconds + 0.001)
                active = i
            else
                break
        }
        return active
    }

    // The column is free to move past the first and last line so early and
    // late phrases still sit at the anchor instead of pinning to an edge.
    function syncPosition() {
        if (activeIndex < 0) {
            track.y = 0
            return
        }
        const item = linesRepeater.itemAt(activeIndex)
        if (!item) {
            retryTimer.restart()
            return
        }
        track.y = anchorCenter - item.y - item.height / 2
    }

    function resetTrack() {
        track.y = 0
        retryTimer.restart()
    }

    onActiveIndexChanged: Qt.callLater(syncPosition)
    onWindowHeightChanged: Qt.callLater(syncPosition)

    Component.onCompleted: Qt.callLater(syncPosition)

    Connections {
        target: root.nowPlaying
        function onTrackChanged() {
            root.resetTrack()
        }
    }

    Timer {
        id: retryTimer
        interval: 16
        repeat: true
        onTriggered: {
            if (root.activeIndex < 0) {
                stop()
                return
            }
            if (linesRepeater.itemAt(root.activeIndex)) {
                stop()
                root.syncPosition()
            }
        }
    }

    Item {
        id: viewport
        anchors.fill: parent
        clip: true

        Column {
            id: track
            width: root.width * root.theme.lyricsWidthCoefficient
            spacing: root.lineSpacing

            Behavior on y {
                NumberAnimation {
                    duration: 720
                    easing.type: Easing.OutCubic
                }
            }

            Repeater {
                id: linesRepeater
                model: root.lines

                delegate: Item {
                    id: lineItem

                    required property var modelData
                    required property int index

                    width: track.width
                    height: textItem.implicitHeight

                    readonly property int distance: Math.abs(index - root.activeIndex)
                    readonly property bool active: index === root.activeIndex
                    readonly property real blur: active ? 0
                        : Math.min(6, (distance + 0.75) * 1.25)

                    // Approximate the mask-image gradient in the stylesheet:
                    // rows lose contrast as they approach either edge.
                    readonly property real edgeFade: {
                        const centerInView = lineItem.y + track.y + lineItem.height / 2
                        const top = Math.min(1,
                            Math.max(0, (centerInView - root.height * 0.02) / (root.height * 0.16)))
                        const bottom = Math.min(1,
                            Math.max(0, (root.height * 0.98 - centerInView) / (root.height * 0.16)))
                        return Math.min(top, bottom)
                    }

                    opacity: (active ? 1.0 : 0.18) * edgeFade
                    scale: active ? 1.0 : 0.985
                    transformOrigin: Item.Left

                    Behavior on opacity {
                        NumberAnimation { duration: 280; easing.type: Easing.OutCubic }
                    }
                    Behavior on scale {
                        NumberAnimation { duration: 520; easing.type: Easing.OutCubic }
                    }

                    Text {
                        id: textItem
                        width: parent.width
                        text: lineItem.modelData.text
                        wrapMode: Text.Wrap
                        color: "#ffffff"
                        smooth: true
                        font.family: root.theme.fontFamily
                        font.pixelSize: root.fontSize
                        font.weight: Font.Bold
                        font.hintingPreference: Font.PreferNoHinting
                        lineHeight: root.theme.lyricsLineHeight
                        lineHeightMode: Text.ProportionalHeight

                        layer.enabled: lineItem.blur > 0.02
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: Math.min(1.0, lineItem.blur / 6.0)
                            blurMax: 18

                            Behavior on blur {
                                NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                            }
                        }
                    }

                    onHeightChanged: Qt.callLater(root.syncPosition)
                    Component.onCompleted: Qt.callLater(root.syncPosition)
                }
            }

            onChildrenRectChanged: Qt.callLater(root.syncPosition)
        }
    }
}
