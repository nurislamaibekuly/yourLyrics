import QtQuick
import "../ui"

// First-run installer: drag the icon onto the folder, or press Install.
Window {
    id: win

    width: 500
    height: 316
    minimumWidth: width
    maximumWidth: width
    minimumHeight: height
    maximumHeight: height
    visible: true
    color: "#1e1e1e"
    title: uninstalling ? "Remove yourLyrics" : "Install yourLyrics"

    readonly property bool uninstalling: installer.mode === "uninstall"
    readonly property bool working: installer.state === 1
    readonly property bool done: installer.state === 2
    readonly property bool failed: installer.state === 3

    FontLoader { source: "qrc:/shared/fonts/SF-Pro-Display-Regular.otf" }
    FontLoader { source: "qrc:/shared/fonts/SF-Pro-Display-Semibold.otf" }

    function primary() {
        if (uninstalling)
            done ? installer.quit() : installer.uninstall()
        else
            done ? installer.openInstalled() : installer.install()
    }

    Rectangle {
        anchors.fill: parent
        color: win.color
    }

    // Easter egg: dragging the folder into the app gets a quip instead.
    property string quip: ""
    property int quipCount: 0
    readonly property var quips: [
        "Wrong way around.",
        "yourLyrics can't hold all your apps.",
        "That's not how any of this works.",
        "Okay, now you're just messing with me."
    ]

    function refuse() {
        quip = quips[Math.min(quipCount, quips.length - 1)]
        quipCount += 1
        shake.restart()
        quipTimer.restart()
    }

    Timer {
        id: quipTimer
        interval: 2600
        onTriggered: win.quip = ""
    }

    function beginDrag(item, handler) {
        ghost.from = item
        ghost.offset = Qt.point(handler.centroid.pressPosition.x, handler.centroid.pressPosition.y)
        ghost.moveTo(handler.centroid.scenePosition)
        ghost.visible = true
    }

    Shortcut { sequences: ["Return", "Enter"]; enabled: !win.working; onActivated: win.primary() }
    Shortcut { sequence: "Escape"; enabled: !win.working; onActivated: installer.quit() }

    // Icon -> folder
    Row {
        id: stage
        anchors.horizontalCenter: parent.horizontalCenter
        y: 26
        spacing: 32

        Column {
            spacing: 8

            Item {
                width: 124
                height: 124

                // Stays in place; dims while its copy is being dragged.
                Image {
                    id: icon
                    x: 12
                    y: 12
                    width: 100
                    height: 100
                    source: "qrc:/shared/icon.png"
                    sourceSize: Qt.size(224, 224)
                    smooth: true
                    mipmap: true
                    opacity: (ghost.visible && ghost.from === icon) || win.working || win.done ? 0.4 : 1
                    scale: win.overIcon ? 1.08 : 1
                    Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                    transform: Translate { id: shakeShift }

                    DragHandler {
                        id: drag
                        target: null
                        enabled: !win.uninstalling && !win.working && !win.done && !ghostAnim.running
                        dragThreshold: 2
                        onActiveChanged: {
                            if (active) {
                                win.beginDrag(icon, drag)
                                return
                            }
                            if (win.ghostOver(folder)) {
                                ghost.dropInto(folder)
                            } else {
                                ghost.goHome()
                            }
                        }
                        onCentroidChanged: if (active) ghost.moveTo(centroid.scenePosition)
                    }
                }
            }

            FadedText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "yourLyrics"
                color: "#a6ffffff"
                font.family: "SF Pro Display"
                font.pixelSize: 12
            }
        }

        FadedText {
            visible: !win.uninstalling
            y: 62 - height / 2
            text: "\u2192"
            color: "#4dffffff"
            font.pixelSize: 22
        }

        Column {
            visible: !win.uninstalling
            spacing: 8

            Image {
                id: folder
                width: 124
                height: 124
                source: "qrc:/icons/install-folder.png"
                smooth: true
                mipmap: true
                scale: win.overFolder ? 1.08 : 1
                opacity: ghost.visible && ghost.from === folder ? 0.4 : 1
                Behavior on scale { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }

                DragHandler {
                    id: folderDrag
                    target: null
                    enabled: !win.working && !win.done && !ghostAnim.running
                    dragThreshold: 2
                    onActiveChanged: {
                        if (active) {
                            win.beginDrag(folder, folderDrag)
                            return
                        }
                        const refused = win.ghostOver(icon)
                        ghost.goHome()
                        if (refused)
                            win.refuse()
                    }
                    onCentroidChanged: if (active) ghost.moveTo(centroid.scenePosition)
                }
            }

            FadedText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: installer.folderName
                color: "#a6ffffff"
                font.family: "SF Pro Display"
                font.pixelSize: 12
            }
        }
    }

    // The copy that follows the cursor, drawn above everything.
    // Whether the dragged copy's centre is over an item. Used on release too,
    // when the handler is no longer active.
    function ghostOver(item) {
        return ghost.visible && item.contains(ghost.mapToItem(item, ghost.width / 2, ghost.height / 2))
    }
    readonly property bool overFolder: drag.active && !uninstalling && ghost.x + ghost.y > -1e9 && ghostOver(folder)
    readonly property bool overIcon: folderDrag.active && ghost.x + ghost.y > -1e9 && ghostOver(icon)

    // The app shaking its head.
    SequentialAnimation {
        id: shake
        NumberAnimation { target: shakeShift; property: "x"; to: -8; duration: 50 }
        NumberAnimation { target: shakeShift; property: "x"; to: 8; duration: 70 }
        NumberAnimation { target: shakeShift; property: "x"; to: -6; duration: 70 }
        NumberAnimation { target: shakeShift; property: "x"; to: 5; duration: 70 }
        NumberAnimation { target: shakeShift; property: "x"; to: -2; duration: 60 }
        NumberAnimation { target: shakeShift; property: "x"; to: 0; duration: 50 }
    }

    Image {
        id: ghost
        property point offset
        property Item from: icon
        visible: false
        z: 10
        width: from.width
        height: from.height
        source: from.source
        smooth: true
        mipmap: true

        function moveTo(p) {
            x = p.x - offset.x
            y = p.y - offset.y
        }
        function goHome() {
            const home = from.mapToItem(win.contentItem, 0, 0)
            ghostAnim.toX = home.x
            ghostAnim.toY = home.y
            ghostAnim.toScale = 1
            ghostAnim.toOpacity = 1
            ghostAnim.doInstall = false
            ghostAnim.start()
        }
        function dropInto(target) {
            const c = target.mapToItem(win.contentItem, target.width / 2, target.height / 2)
            ghostAnim.toX = c.x - width / 2
            ghostAnim.toY = c.y - height / 2
            ghostAnim.toScale = 0.4
            ghostAnim.toOpacity = 0
            ghostAnim.doInstall = true
            ghostAnim.start()
        }
    }

    ParallelAnimation {
        id: ghostAnim
        property real toX
        property real toY
        property real toScale: 1
        property real toOpacity: 1
        property bool doInstall: false
        NumberAnimation { target: ghost; property: "x"; to: ghostAnim.toX; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: ghost; property: "y"; to: ghostAnim.toY; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: ghost; property: "scale"; to: ghostAnim.toScale; duration: 220; easing.type: Easing.OutCubic }
        NumberAnimation { target: ghost; property: "opacity"; to: ghostAnim.toOpacity; duration: 220; easing.type: Easing.InCubic }
        onFinished: {
            ghost.visible = false
            ghost.scale = 1
            ghost.opacity = 1
            if (doInstall)
                installer.install()
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 200
        width: parent.width - 64
        spacing: 6

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            color: "white"
            font.family: "SF Pro Display"
            font.pixelSize: 17
            font.weight: Font.DemiBold
            text: {
                if (win.uninstalling)
                    return win.done ? "yourLyrics was removed" : "Remove yourLyrics?"
                if (win.done)
                    return "yourLyrics is installed"
                if (win.working)
                    return "Installing…"
                if (win.failed)
                    return "Couldn't install yourLyrics"
                if (win.quip !== "")
                    return win.quip
                return "Drag yourLyrics to " + installer.folderName
            }
        }

        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            color: win.failed ? "#ff8a80" : "#8e8e93"
            font.family: "SF Pro Display"
            font.pixelSize: 12
            text: win.failed ? installer.error : installer.targetDisplayPath
        }
    }

    // Progress
    Rectangle {
        visible: win.working
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 30
        width: 240
        height: 4
        radius: 2
        color: "#26ffffff"

        Rectangle {
            width: parent.width * installer.progress
            height: parent.height
            radius: 2
            color: "white"
        }
    }

    Row {
        visible: !win.working
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: 16
        spacing: 8

        FadedText {
            visible: installer.canAddDesktopShortcut && !win.done
            anchors.verticalCenter: parent.verticalCenter
            rightPadding: 12
            text: (installer.desktopShortcut ? "☑" : "☐") + "  Desktop shortcut"
            color: "#b3ffffff"
            font.family: "SF Pro Display"
            font.pixelSize: 13
            TapHandler { onTapped: installer.desktopShortcut = !installer.desktopShortcut }
        }

        Button {
            visible: !win.done
            label: win.uninstalling ? "Cancel" : "Not now"
            onClicked: win.uninstalling ? installer.quit() : installer.skip()
        }

        Button {
            primary: true
            label: {
                if (win.uninstalling)
                    return win.done ? "Close" : "Remove"
                if (win.done)
                    return "Open"
                return win.failed ? "Try Again" : "Install"
            }
            onClicked: win.primary()
        }
    }

    component Button: Rectangle {
        id: button
        property string label
        property bool primary: false
        signal clicked()

        width: Math.max(76, buttonText.implicitWidth + 24)
        height: 26
        radius: 6
        color: primary ? (area.pressed ? "#0a6fd8" : "#0a84ff") : (area.pressed ? "#4a4a4d" : "#3a3a3c")

        Text {
            id: buttonText
            anchors.centerIn: parent
            text: button.label
            color: "white"
            font.family: "SF Pro Display"
            font.pixelSize: 13
            font.weight: Font.Medium
        }

        MouseArea {
            id: area
            anchors.fill: parent
            onClicked: button.clicked()
        }
    }
}
