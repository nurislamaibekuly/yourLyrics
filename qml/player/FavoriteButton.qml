import QtQuick
import QtQuick.Effects

// The star beside the title, as in Apple Music: filled with a faint glow for a favorite,
// and it bounces when a song becomes one. Held down, or with the right button, it opens the list.
Item {
    id: root

    required property var nowPlaying
    property real buttonSize: 23
    property real iconSize: 18
    property bool plain: false
    readonly property bool available: nowPlaying.artist.length > 0
    readonly property bool on: (favorites.revision, favorites.has(nowPlaying.title, nowPlaying.artist))

    signal listRequested()

    width: buttonSize
    height: buttonSize

    Accessible.role: Accessible.CheckBox
    Accessible.name: "Favorite"
    Accessible.checked: on
    Accessible.onPressAction: press()
    Accessible.onToggleAction: press()

    function press() {
        if (favorites.toggleCurrent()) {
            bounce.restart()
        } else {
            bounce.stop()
            star.scale = 1
        }
    }
    // Another song's star doesn't go on bouncing.
    Connections {
        target: root.nowPlaying
        function onTrackChanged() { if (!root.on) { bounce.stop(); star.scale = 1 } }
    }

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: root.plain ? (mouse.pressed ? "#14ffffff" : "transparent")
            : mouse.pressed ? "#1affffff" : mouse.containsMouse ? "#3affffff" : "#24ffffff"
        border.width: root.plain ? 0 : 1
        border.color: "#14ffffff"
        Behavior on color { ColorAnimation { duration: 160 } }
    }

    Item {
        // Room for the glow and the bounce.
        anchors.centerIn: parent
        width: root.iconSize * 2
        height: width
        opacity: 0.92
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/plus_lighter.frag.qsb"
        }

        Image {
            id: star
            anchors.centerIn: parent
            width: root.iconSize
            height: width
            source: root.on ? "qrc:/icons/star-filled.svg" : "qrc:/icons/star.svg"
            sourceSize: Qt.size(128, 128)
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
            layer.enabled: root.on
            layer.smooth: true
            layer.textureSize: Qt.size(128, 128)
            layer.effect: MultiEffect {
                shadowEnabled: true
                shadowColor: "#ffffff"
                shadowOpacity: 0.2
                shadowBlur: 1
                blurMax: 10
            }
            // Measured from Apple's own "bounce up" symbol effect.
            SequentialAnimation {
                id: bounce
                NumberAnimation { target: star; property: "scale"; from: 1; to: 1.25; duration: 213; easing.type: Easing.InOutQuad }
                NumberAnimation { target: star; property: "scale"; to: 0.91; duration: 230; easing.type: Easing.InOutSine }
                NumberAnimation { target: star; property: "scale"; to: 1; duration: 210; easing.type: Easing.InOutSine }
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function (ev) {
            if (ev.button === Qt.RightButton)
                root.listRequested()
            else
                root.press()
        }
        onPressAndHold: function (ev) { if (ev.button === Qt.LeftButton) root.listRequested() }
    }
}
