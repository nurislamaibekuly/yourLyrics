import QtCore
import QtQuick
import QtQuick.Window

// The current line on top of every other app. Clicks go through to what is below, except on
// the line itself while yourLyrics is in front (`movable`): then it can be dragged.
Window {
    id: root

    required property var nowPlaying
    required property var theme
    property alias showPronunciation: words.showPronunciation
    property alias showTranslation: words.showTranslation
    property bool movable: false
    // Shows a sample line when nothing is sung.
    property bool placing: false

    // Only a press on the line itself is taken; the window around it is bigger. The window
    // can't feel the pointer while clicks go through it, so this looks where it is.
    property bool pointerOn: false
    readonly property bool catching: drag.pressed || (movable && words.shown && pointerOn)
    onCatchingChanged: wallpaperHost.letClicksThrough(root, !catching)
    Timer {
        interval: 60
        repeat: true
        running: root.movable && words.shown
        triggeredOnStart: true
        onTriggered: root.pointerOn = wallpaperHost.canSeePointer ? root.onLine(wallpaperHost.pointer()) : root.placing
        onRunningChanged: if (!running) root.pointerOn = false
    }
    function onLine(at) {
        const box = words.box
        const px = at.x - root.x - box.x
        const py = at.y - root.y - box.y
        return px >= 0 && py >= 0 && px <= box.width && py <= box.height
    }

    transientParent: null
    title: "yourLyrics Floating Lyrics"
    color: "transparent"
    flags: Qt.Tool | Qt.FramelessWindowHint | Qt.NoDropShadowWindowHint | Qt.WindowStaysOnTopHint
        | Qt.WindowDoesNotAcceptFocus
        // Elsewhere the system is told itself: Qt would go on dropping presses that are let in.
        | (Qt.platform.os === "linux" ? Qt.WindowTransparentForInput : 0)

    Settings {
        id: saved
        category: "floatingLyrics"
        // The middle of the words, so they stay put when their size changes.
        property real middleX: -1
        property real middleY: -1
    }
    property real middleX: 0
    property real middleY: 0

    readonly property real shownSize: Math.min(appSettings.floatingSize, area().width / 33)
    width: words.wantedWidth
    height: words.wantedHeight
    onWidthChanged: if (ready) place()
    onHeightChanged: if (ready) place()
    property bool ready: false

    function fitGlass() {
        if (ready)
            wallpaperHost.setGlass(root, words.box, words.boxRadius, words.boxOpacity, words.look === "light")
    }

    function screenAt(x, y) {
        return Qt.application.screens.find(s => x >= s.virtualX && x < s.virtualX + s.width
                                             && y >= s.virtualY && y < s.virtualY + s.height)
    }
    function area() { return screenAt(middleX, middleY) || Qt.application.screens[0] }

    // Keeps all of it on the screen its middle is on.
    function place() {
        const on = area()
        const left = Math.max(on.virtualX, Math.min(on.virtualX + on.width - width, middleX - width / 2))
        const top = Math.max(on.virtualY, Math.min(on.virtualY + on.height - height, middleY - height / 2))
        wallpaperHost.moveFloating(root, Math.round(left), Math.round(top))
    }

    Component.onCompleted: {
        const home = Qt.application.screens[0]
        const known = saved.middleX >= 0 || saved.middleY >= 0
        if (known && screenAt(saved.middleX, saved.middleY)) {
            middleX = saved.middleX
            middleY = saved.middleY
        } else {
            middleX = home.virtualX + home.width / 2
            middleY = home.virtualY + home.height - 90 - height / 2
        }
        ready = true
        place()
        wallpaperHost.showFloating(root)
        wallpaperHost.letClicksThrough(root, !catching)
        fitGlass()
    }
    // A screen was unplugged.
    Connections {
        target: Qt.application
        function onScreensChanged() { root.place() }
    }

    FloatingWords {
        id: words
        anchors.fill: parent
        nowPlaying: root.nowPlaying
        theme: root.theme
        textSize: root.shownSize
        look: appSettings.floatingStyle
        placing: root.placing
        held: root.catching
        glass: wallpaperHost.hasGlass
        onBoxChanged: root.fitGlass()
        onBoxOpacityChanged: root.fitGlass()
        onBoxRadiusChanged: root.fitGlass()
        onLookChanged: root.fitGlass()
    }

    MouseArea {
        anchors.fill: parent
        id: drag
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property point from
        property point middle
        onPressed: function (mouse) {
            from = mapToGlobal(mouse.x, mouse.y)
            middle = Qt.point(root.middleX, root.middleY)
        }
        onPositionChanged: function (mouse) {
            const at = mapToGlobal(mouse.x, mouse.y)
            let x = middle.x + at.x - from.x
            // The middle of the screen holds on to it a little.
            const screen = root.area()
            if (Math.abs(x - screen.virtualX - screen.width / 2) < 10)
                x = screen.virtualX + screen.width / 2
            const y = middle.y + at.y - from.y
            if (!root.screenAt(x, y))
                return
            root.middleX = x
            root.middleY = y
            root.place()
        }
        onReleased: {
            saved.middleX = root.middleX
            saved.middleY = root.middleY
        }
        onWheel: function (wheel) {
            const by = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y * 0.08 : wheel.angleDelta.y / 60
            appSettings.floatingSize = root.shownSize + by
        }
    }
}
