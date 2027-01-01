pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import "../solarium"

Item {
    id: root

    required property var nowPlaying
    required property var appWindow
    required property var theme
    required property var menuView
    property real buttonSize: 23
    property real iconSize: -1
    property string iconSource: "qrc:/shared/icons/dots.svg"
    property bool transparentBackground: false
    property bool glassButton: false
    // macOS 15: three small dots in plain see-through white.
    property bool classic: false
    property bool focused: false
    property Item backdropSource: null
    property string menuPlacement: "bottom-end"
    // More entries, for layouts without buttons of their own for them.
    property var extraItems: []
    property real morphAlpha: 1.0
    readonly property bool open: menuView ? menuView.isOpen : false

    signal openSettings()
    signal openLyrics()
    signal openSources()
    signal openAmbient()

    width: buttonSize
    height: buttonSize

    function openMenu() {
        if (menuView)
            menuView.openAt(root, buildMenuItems(), menuPlacement)
    }

    function buildMenuItems() {
        const items = [
            {
                label: "Lyrics & Artwork",
                symbol: "qrc:/icons/sym-lyrics.png",
                onSelect: function () { root.openLyrics() }
            },
            {
                label: "Ambient mode",
                symbol: "qrc:/icons/sf-sparkle.png",
                onSelect: function () { root.openAmbient() }
            }
        ]
        if (root.nowPlaying && root.nowPlaying.sourcesSupported)
            items.push({
                label: "Music app",
                symbol: "qrc:/icons/sf-music-note.png",
                stay: true,
                onSelect: function () { root.openSources() }
            })
        return items.concat(extraItems, [{
            label: "Settings",
            symbol: "qrc:/icons/sym-gear.png",
            onSelect: function () { root.openSettings() }
        }])
    }

    readonly property bool hideBackground: root.transparentBackground || Boolean(root.appWindow && root.appWindow.liquidGlass)
    property real focusProgress: root.focused ? 1.0 : 0.0
    Behavior on focusProgress {
        NumberAnimation {
            duration: 220
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.morphAlpha
        scale: 1.0 + 0.12 * root.focusProgress
        transformOrigin: Item.Center

        Loader {
            anchors.fill: parent
            active: root.glassButton && root.appWindow.liquidGlass
            sourceComponent: GlassPillSurface {
                backdropSource: root.backdropSource
                pressScaleAmount: 0
                pressTranslateAmount: 0
            }
        }

        Rectangle {
            anchors.fill: parent
            visible: !root.glassButton || !root.appWindow.liquidGlass
            radius: width / 2
            color: root.hideBackground
                 ? (mouse.pressed ? "#14ffffff" : "transparent")
                 : (mouse.pressed ? "#1affffff"
                    : (mouse.containsMouse || root.open) ? "#3affffff" : "#24ffffff")
            border.width: root.hideBackground ? 0 : 1
            border.color: "#14ffffff"
            Behavior on color { ColorAnimation { duration: 160 } }
        }

        // Apple TV focus fill: smooth solid white pill/circle
        Rectangle {
            anchors.fill: parent
            radius: width / 2
            color: "#f2f2f5"
            opacity: root.focusProgress
            visible: opacity > 0.001
            antialiasing: true
        }

        Row {
            visible: root.classic
            anchors.centerIn: parent
            spacing: 3
            opacity: 0.55
            Repeater {
                model: 3
                Rectangle { width: 3; height: 3; radius: 1.5; color: "#ffffff"; antialiasing: true }
            }
        }

        Image {
            anchors.centerIn: parent
            width: root.iconSize > 0 ? root.iconSize : root.buttonSize * 0.68
            height: width
            source: root.iconSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: root.classic ? 0 : 0.92 * (1.0 - root.focusProgress)
            visible: opacity > 0.001
            layer.enabled: true
            layer.smooth: true
            layer.effect: ShaderEffect {
                vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
            }
        }

        // Dark icon when focused on solid white background
        Image {
            anchors.centerIn: parent
            width: root.iconSize > 0 ? root.iconSize : root.buttonSize * 0.68
            height: width
            source: root.iconSource
            fillMode: Image.PreserveAspectFit
            smooth: true
            opacity: root.focusProgress
            visible: opacity > 0.001
            layer.enabled: root.focusProgress > 0.001
            layer.smooth: true
            layer.effect: MultiEffect {
                colorization: 1.0
                colorizationColor: "#121214"
            }
        }
    }

    // iOS 18 press-drag-release trigger matching menuview.js:
    // opens on press; quick tap keeps open; hold (>300ms) or drag (>10px)
    // highlights items and selects on release.
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.ArrowCursor
        preventStealing: true

        property double pressTime: 0
        property real pressX: 0
        property real pressY: 0
        property bool openedOnPress: false

        onPressed: function (ev) {
            if (!root.menuView) return
            if (root.menuView.isOpen) {
                openedOnPress = false
                root.menuView.close()
                return
            }
            openedOnPress = true
            pressTime = Date.now()
            pressX = ev.x
            pressY = ev.y
            root.openMenu()
            const p = mapToItem(root.menuView, ev.x, ev.y)
            root.menuView.beginDragAtRootPos(p.x, p.y)
        }

        onPositionChanged: function (ev) {
            if (!openedOnPress || !root.menuView || !root.menuView.isOpen) return
            const p = mapToItem(root.menuView, ev.x, ev.y)
            root.menuView.highlightAtRootPos(p.x, p.y)
        }

        onReleased: function (ev) {
            if (!openedOnPress || !root.menuView || !root.menuView.isOpen) {
                openedOnPress = false
                return
            }
            openedOnPress = false
            const held = (Date.now() - pressTime) > 300
                || Math.hypot(ev.x - pressX, ev.y - pressY) > 10
            if (!held) {
                root.menuView.cancelDrag()
                return
            }
            const p = mapToItem(root.menuView, ev.x, ev.y)
            root.menuView.finishDragAtRootPos(p.x, p.y)
        }

        onCanceled: {
            openedOnPress = false
            if (root.menuView)
                root.menuView.cancelDrag()
        }
    }
}
