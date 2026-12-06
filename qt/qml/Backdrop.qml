pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects

Item {
    id: root

    required property var nowPlaying
    required property var theme
    property bool lyricsVisible: true

    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    Image {
        id: artworkBackdrop
        anchors.fill: parent
        source: root.nowPlaying.artwork.length > 0 ? root.nowPlaying.artwork : "qrc:/shared/fallback.png"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: true
        smooth: true

        SequentialAnimation {
            loops: Animation.Infinite
            NumberAnimation {
                target: artworkBackdrop
                property: "scale"
                from: 1.12
                to: 1.19
                duration: 26000
                easing.type: Easing.InOutSine
            }
            NumberAnimation {
                target: artworkBackdrop
                property: "scale"
                from: 1.19
                to: 1.12
                duration: 26000
                easing.type: Easing.InOutSine
            }
        }

        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 0.88
            blurMax: 128
            saturation: root.lyricsVisible ? 1.45 : 1.05
            brightness: root.lyricsVisible ? 0.98 : 0.82
            contrast: 0.04

            Behavior on saturation {
                NumberAnimation { duration: 450; easing.type: Easing.OutCubic }
            }
            Behavior on brightness {
                NumberAnimation { duration: 450; easing.type: Easing.OutCubic }
            }
        }
    }

    // A slow, soft bloom keeps the backdrop alive without an audio analyser.
    Rectangle {
        id: bloom
        width: Math.max(root.width, root.height) * 0.82
        height: width
        radius: width / 2
        x: root.width * 0.66 - width / 2
        y: root.height * 0.34 - height / 2
        color: root.lyricsVisible ? "#35ffd1a1" : "#22ffd1a1"
        opacity: 0.18
        layer.enabled: true
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1.0
            blurMax: 128
        }

        SequentialAnimation {
            loops: Animation.Infinite
            NumberAnimation { target: bloom; property: "scale"; to: 1.09; duration: 9000; easing.type: Easing.InOutSine }
            NumberAnimation { target: bloom; property: "scale"; to: 0.96; duration: 9000; easing.type: Easing.InOutSine }
        }
        SequentialAnimation {
            loops: Animation.Infinite
            NumberAnimation { target: bloom; property: "opacity"; to: 0.28; duration: 7000; easing.type: Easing.InOutSine }
            NumberAnimation { target: bloom; property: "opacity"; to: 0.14; duration: 7000; easing.type: Easing.InOutSine }
        }
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#70000000" }
            GradientStop { position: 0.18; color: "#18000000" }
            GradientStop { position: 0.55; color: "#00000000" }
            GradientStop { position: 0.82; color: "#22000000" }
            GradientStop { position: 1.0; color: "#66000000" }
        }
    }
}
