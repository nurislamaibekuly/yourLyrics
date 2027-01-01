pragma ComponentBehavior: Bound

import QtQuick

Item {
    id: root

    required property var nowPlaying
    required property var theme
    property string uiStyle: "macos"
    property real windowWidth: 1335
    property real windowHeight: 935
    // Phone landscape: the buttons grow with the artwork once the window outgrows a phone.
    property real artworkSize: 0

    readonly property bool isIos: uiStyle === "ios"
    readonly property bool isPhoneLandscape: uiStyle === "phone_landscape"
    readonly property bool isCompactMobile: isIos || isPhoneLandscape
    readonly property bool isIpados: uiStyle === "ipados"
    // macOS 15, in Apple's points: three buttons in the middle and the lyrics button at the end,
    // all in plain see-through white.
    readonly property bool isOldMac: uiStyle === "macos_old"
    property bool lyricsVisible: true
    property bool lyricsAvailable: true
    signal toggleLyrics()
    readonly property real iosCluster: Math.min(windowWidth, 460)
    // iPhone landscape: Apple's points, scaled to the window. 0 sizes by the artwork instead.
    property real phoneUnit: 0

    readonly property real baseAuxSize: Math.max(theme.auxMinSize, windowHeight * theme.auxSizeRatio)
    property real auxSize: isOldMac ? 28 : isCompactMobile
        ? baseAuxSize
        : Math.min(baseAuxSize, Math.max(20, width * 0.14))

    readonly property real basePlayerSize: {
        if (isIos) return iosCluster * 0.135
        if (isPhoneLandscape && phoneUnit > 0) return 64 * phoneUnit
        if (isPhoneLandscape) return Math.max(theme.clamp(38, windowHeight * 0.13, 54), artworkSize * 0.15)
        if (isIpados) return theme.clamp(40, windowHeight * 0.089, 78)
        return Math.max(theme.playerMinSize, windowHeight * theme.playerSizeRatio)
    }
    readonly property real maxFitPlayerSize: Math.max(24, (width - auxSize * 2.1 - 24) / (isIpados ? 3.15 : 3.0))
    property real playerSize: isOldMac ? 34 : isCompactMobile ? basePlayerSize : Math.min(basePlayerSize, maxFitPlayerSize)

    readonly property real basePlayButtonSize: {
        if (isIos) return iosCluster * 0.16
        if (isPhoneLandscape && phoneUnit > 0) return 66 * phoneUnit
        if (isPhoneLandscape) return Math.max(theme.clamp(44, windowHeight * 0.155, 62), artworkSize * 0.175)
        if (isIpados) return theme.clamp(42, windowHeight * 0.08, 70)
        return basePlayerSize
    }
    property real playButtonSize: isOldMac ? 34 : isCompactMobile
        ? basePlayButtonSize
        : Math.min(basePlayButtonSize, isIpados ? playerSize * 1.15 : playerSize)

    readonly property real baseGap: {
        if (isCompactMobile) return Math.max(18, iosCluster * 0.08)
        if (isIpados) return Math.max(6, windowHeight * 0.03)
        return Math.max(12, windowHeight * 0.015)
    }
    property real gap: isOldMac ? 0.5 : isCompactMobile
        ? baseGap
        : Math.max(4, Math.min(baseGap, (width - auxSize * 2.1 - playerSize * 2 - playButtonSize) / 4))

    height: playButtonSize

    component ToggleSymbol: Image {
        id: symbol
        property bool shown: false
        property bool ready: false
        anchors.fill: parent
        fillMode: Image.PreserveAspectFit
        smooth: true
        // Both textures stay resident; only GPU-composited scale transforms animate.
        Component.onCompleted: {
            scale = shown ? 1 : 0
            ready = true
        }
        onShownChanged: {
            if (!ready) return
            enterAnim.stop()
            exitAnim.stop()
            if (shown) {
                enterScaleAnim.from = symbol.scale
                enterAnim.start()
            } else {
                exitAnim.from = symbol.scale
                exitAnim.start()
            }
        }
        SequentialAnimation {
            id: enterAnim
            PauseAnimation { duration: motionCurves.iconEnterDelay }
            NumberAnimation {
                id: enterScaleAnim
                target: symbol
                property: "scale"
                to: 1
                duration: motionCurves.iconSpringDuration
                easing: motionCurves.iconSpring
            }
        }
        NumberAnimation {
            id: exitAnim
            target: symbol
            property: "scale"
            to: 0
            duration: motionCurves.iconExitDuration
            easing: motionCurves.iconExit
        }
    }

    component TransportButton: Item {
        id: button
        property string iconSource: ""
        property real iconWidth: root.playerSize * 0.56
        property real iconHeight: iconWidth
        property bool available: true
        property bool toggle: false
        property bool backward: false
        property bool highlighted: false
        signal activated()
        width: root.playerSize
        height: root.playerSize
        opacity: available ? 1 : 0.4
        readonly property bool pressed: mouse.pressed
        scale: pressed ? 0.85 : 1.0
        Behavior on scale {
            NumberAnimation {
                duration: motionCurves.pressSpringDuration
                easing: motionCurves.pressSpring
            }
        }
        function release() {
            highlighted = true; hideHighlight.restart()
            if (!available) return
            if (!toggle && !skipAnimation.running) skipAnimation.start()
            activated()
        }
        Timer { id: hideHighlight; interval: 200; onTriggered: button.highlighted = false }
        Rectangle {
            id: highlightCircle
            visible: !root.isOldMac
            anchors.fill: parent
            radius: width / 2
            color: "#22ffffff"
            opacity: 0
        }
        onHighlightedChanged: {
            highlightInAnim.stop()
            highlightOutAnim.stop()
            if (highlighted) {
                highlightInAnim.from = highlightCircle.opacity
                highlightInAnim.start()
            } else {
                highlightOutAnim.from = highlightCircle.opacity
                highlightOutAnim.start()
            }
        }
        NumberAnimation {
            id: highlightInAnim
            target: highlightCircle
            property: "opacity"
            to: 1
            duration: 60
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            id: highlightOutAnim
            target: highlightCircle
            property: "opacity"
            to: 0
            duration: 350
            easing.type: Easing.InOutQuad
        }
        Item {
            anchors.centerIn: parent
            width: button.iconWidth; height: button.iconHeight
            scale: button.pressed ? 0.90 : 1.0
            Behavior on scale {
                NumberAnimation {
                    duration: motionCurves.pressSpringDuration
                    easing: motionCurves.pressSpring
                }
            }
            opacity: root.isOldMac ? 0.55 : 1
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: root.isOldMac
                ? Qt.size(Math.ceil(width * 4), Math.ceil(height * 4)) : Qt.size(0, 0)
            layer.effect: root.isOldMac ? null : plusLighter
            ToggleSymbol {
                visible: button.toggle
                source: root.isOldMac ? "qrc:/icons/oldmac-play.svg" : root.isCompactMobile ? "qrc:/icons/phone-play.svg" : "qrc:/icons/play.svg"
                shown: !root.nowPlaying.playing
            }
            ToggleSymbol {
                visible: button.toggle
                source: root.isOldMac ? "qrc:/icons/oldmac-pause.svg" : root.isCompactMobile ? "qrc:/icons/phone-pause.svg" : "qrc:/icons/pause.svg"
                shown: root.nowPlaying.playing
            }
            Item {
                id: arrows
                // Each arrow's share of the width, and where the first one starts.
                readonly property real share: root.isOldMac || root.isCompactMobile ? 0.5 : 0.3125
                readonly property real start: root.isOldMac || root.isCompactMobile ? 0 : 0.1875
                readonly property string icon: root.isOldMac ? "qrc:/icons/oldmac-skip.svg"
                    : root.isCompactMobile ? "qrc:/icons/phone-skip.svg" : "qrc:/icons/skip-arrow.svg"
                anchors.fill: parent
                visible: !button.toggle
                transform: Scale { origin.x: arrows.width/2; xScale: button.backward ? -1 : 1 }
                Image {
                    id: exitingLeft
                    x: arrows.width*arrows.start
                    anchors.verticalCenter: parent.verticalCenter
                    width: arrows.width*arrows.share; height: arrows.height
                    source: arrows.icon
                    fillMode: Image.PreserveAspectFit
                }
                Image {
                    id: exitingRight
                    x: arrows.width*0.5
                    anchors.verticalCenter: parent.verticalCenter
                    width: arrows.width*arrows.share; height: arrows.height
                    transformOrigin: Item.Right
                    scale: 1; opacity: 1
                    source: arrows.icon
                    fillMode: Image.PreserveAspectFit
                }
                Image {
                    id: enteringLeft
                    x: arrows.width*arrows.start-width*0.375
                    anchors.verticalCenter: parent.verticalCenter
                    width: arrows.width*arrows.share; height: arrows.height
                    transformOrigin: Item.Left
                    scale: 0; opacity: 0
                    source: arrows.icon
                    fillMode: Image.PreserveAspectFit
                }
            }
        }
        ParallelAnimation {
            id: skipAnimation
            onStopped: {
                exitingLeft.x = arrows.width*arrows.start
                exitingRight.scale = 1; exitingRight.opacity = 1
                enteringLeft.x = arrows.width*arrows.start-enteringLeft.width*0.375
                enteringLeft.scale = 0; enteringLeft.opacity = 0
            }
            NumberAnimation {
                target: exitingLeft; property: "x"
                from: arrows.width*arrows.start; to: arrows.width*0.5; duration: 600
                easing: motionCurves.skipHandoff
            }
            NumberAnimation {
                target: exitingRight; property: "scale"; from: 1; to: 0; duration: 200
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: exitingRight; property: "opacity"; from: 1; to: 0; duration: 200
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: enteringLeft; property: "scale"; from: 0; to: 1; duration: 600
                easing: motionCurves.skipHandoff
            }
            NumberAnimation {
                target: enteringLeft; property: "x"
                from: arrows.width*arrows.start-enteringLeft.width*0.375; to: arrows.width*arrows.start
                duration: 600
                easing: motionCurves.skipHandoff
            }
            NumberAnimation {
                target: enteringLeft; property: "opacity"; from: 0; to: 1; duration: 600
                easing: motionCurves.skipHandoff
            }
        }
        MouseArea {
            id: mouse
            anchors.fill: parent
            enabled: button.available
            onPressed: { button.highlighted = true; hideHighlight.stop() }
            onReleased: button.release()
            onCanceled: hideHighlight.restart()
        }
    }

    Component {
        id: plusLighter
        ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }
    }

    component AuxButton: Item {
        id: aux

        property string iconSource: ""
        property bool active: false
        signal activated()

        width: root.auxSize
        height: root.auxSize

        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: aux.active ? "#2bffffff" : mouse.containsMouse ? "#1cffffff" : "transparent"
            Behavior on color { ColorAnimation { duration: 180 } }
        }

        Image {
            anchors.centerIn: parent
            width: root.auxSize * 0.48
            height: width
            source: aux.iconSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: aux.active ? 1.0 : mouse.containsMouse ? 0.9 : 0.68
            Behavior on opacity { NumberAnimation { duration: 180 } }
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        MouseArea {
            id: mouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.ArrowCursor
            onClicked: aux.activated()
        }
    }

    // iOS uses a 3-column equal grid (1/6, 1/2, 5/6) matching ios.css;
    // macOS & iPadOS center the 3 transport buttons with flex gap.
    Item {
        anchors.fill: parent

        TransportButton {
            id: previousButton
            objectName: "previousButton"
            anchors.verticalCenter: parent.verticalCenter
            x: root.isCompactMobile
                ? Math.round(root.width / 6 - width / 2)
                : root.isOldMac ? playButton.x - root.gap - width : Math.round(playButton.x - root.gap - width)
            backward: true
            iconWidth: root.isIos ? (root.iosCluster * 0.1005)
                     : root.isPhoneLandscape ? (root.playerSize * 0.61)
                     : root.isIpados ? (root.playerSize * 0.78)
                     : root.isOldMac ? 22.5 : (root.playerSize * 0.70)
            iconHeight: root.isIos ? (root.iosCluster * 0.0595)
                      : root.isPhoneLandscape ? (root.playerSize * 0.361)
                      : root.isIpados ? (root.playerSize * 0.62)
                      : root.isOldMac ? 13 : (root.playerSize * 0.44)
            available: root.nowPlaying.controlsAvailable
            onActivated: root.nowPlaying.previous()
        }

        TransportButton {
            id: playButton
            objectName: "playPauseButton"
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round((root.width - width) / 2)
            width: root.playButtonSize
            height: root.playButtonSize
            toggle: true
            iconWidth: root.isIos ? (root.iosCluster * 0.132)
                     : root.isPhoneLandscape ? (root.playButtonSize * 0.72)
                     : root.isIpados ? (root.playButtonSize * 0.72)
                     : root.isOldMac ? 17.5 : (root.playButtonSize * 0.56)
            iconHeight: iconWidth
            available: root.nowPlaying.controlsAvailable
            onActivated: root.nowPlaying.togglePlay()
        }

        TransportButton {
            id: nextButton
            objectName: "nextButton"
            anchors.verticalCenter: parent.verticalCenter
            x: root.isCompactMobile
                ? Math.round((root.width * 5) / 6 - width / 2)
                : root.isOldMac ? playButton.x + playButton.width + root.gap : Math.round(playButton.x + playButton.width + root.gap)
            iconWidth: root.isIos ? (root.iosCluster * 0.1005)
                     : root.isPhoneLandscape ? (root.playerSize * 0.61)
                     : root.isIpados ? (root.playerSize * 0.78)
                     : root.isOldMac ? 22.5 : (root.playerSize * 0.70)
            iconHeight: root.isIos ? (root.iosCluster * 0.0595)
                      : root.isPhoneLandscape ? (root.playerSize * 0.361)
                      : root.isIpados ? (root.playerSize * 0.62)
                      : root.isOldMac ? 13 : (root.playerSize * 0.44)
            available: root.nowPlaying.controlsAvailable
            onActivated: root.nowPlaying.next()
        }
    }

    AuxButton {
        id: shuffleButton
        visible: !root.isCompactMobile && !root.isOldMac
        x: -root.auxSize * 0.18
        anchors.verticalCenter: parent.verticalCenter
        iconSource: "qrc:/icons/shuffle.svg"
        active: false
        onActivated: active = !active
    }

    AuxButton {
        id: repeatButton
        visible: !root.isCompactMobile && !root.isOldMac
        x: parent.width - width + root.auxSize * 0.18
        anchors.verticalCenter: parent.verticalCenter
        iconSource: "qrc:/icons/repeat.svg"
        active: false
        onActivated: active = !active
    }

    Item {
        visible: root.isOldMac
        // The plate reaches a little past the end of the bar.
        x: parent.width - width + 1.75
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: 0.25
        width: 27
        height: 22

        Rectangle {
            anchors.fill: parent
            radius: 5.5
            color: "#ffffff"
            antialiasing: true
            opacity: root.lyricsVisible && root.lyricsAvailable ? 0.05 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }

        Image {
            anchors.centerIn: parent
            width: 14
            height: 13.5
            source: "qrc:/icons/oldmac-lyrics.svg"
            sourceSize: Qt.size(56, 54)
            mipmap: true
            smooth: true
            // Fainter still when the song has no lyrics to show.
            opacity: !root.lyricsAvailable ? 0.25 : root.lyricsVisible ? 0.70 : 0.50
            Behavior on opacity { NumberAnimation { duration: 180 } }
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.lyricsAvailable
            cursorShape: Qt.ArrowCursor
            onClicked: root.toggleLyrics()
        }
    }
}
