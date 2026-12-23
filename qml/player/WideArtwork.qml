import QtQuick
import QtQuick.Window

// The album's wide picture, filling the window. It arrives like a lens finding focus: blurred
// and slightly closer first, then sharp. One picture replaces another the same way, blurriest
// halfway, so two sharp pictures are never on top of each other. With no source the layer goes
// back out of focus and leaves whatever is behind it.
Item {
    id: root

    property string source: ""
    property bool shown: false
    // 1 once it covers everything behind it.
    property real mix: shown ? 1 : 0
    Behavior on mix { NumberAnimation { duration: 1000; easing.type: Easing.InOutSine } }
    // How far the immersive artwork has opened: the picture comes and goes with it.
    property real open: 1
    readonly property real presence: mix * open
    // Halfway through a change of pictures.
    readonly property real changing: dissolve.running && dissolve.from < 1 ? Math.pow(Math.sin(Math.PI * dissolve.progress), 0.7) : 0
    property Image front: null

    function sync() {
        if (source.length === 0) {
            shown = false
            return
        }
        dissolve.complete()
        const next = front === first ? second : first
        if (front && String(front.source) === source) {
            shown = true
            return
        }
        next.source = source
        present(next)
    }
    function present(image) {
        if (image === front || image.status !== Image.Ready || String(image.source) !== source)
            return
        const covered = mix > 0.001 && front !== null
        front = image
        dissolve.incoming = image
        dissolve.from = covered ? 0 : 1
        dissolve.restart()
        shown = true
    }
    onSourceChanged: sync()
    Component.onCompleted: sync()

    clip: true
    // There early while still blurred, so the sharpening is what is seen, not a fade.
    opacity: Math.min(1, presence * 1.6) * (2 - Math.min(1, presence * 1.6))
    visible: presence > 0.001

    component Picture: Image {
        anchors.fill: parent
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        opacity: 0
        z: root.front === this ? 1 : 0
        fillMode: Image.PreserveAspectCrop
        onStatusChanged: root.present(this)
    }
    Item {
        id: pictures
        anchors.fill: parent
        scale: 1.07 - 0.07 * root.presence
        Picture { id: first }
        Picture { id: second }
    }

    ShaderEffectSource {
        id: snapshot
        sourceItem: pictures
        hideSource: true
        visible: false
        live: root.visible
        smooth: true
        mipmap: true
        readonly property real density: Math.min(Screen.devicePixelRatio * appSettings.uiScale, 4096 / Math.max(1, root.width))
        textureSize: Qt.size(Math.max(1, Math.round(root.width * density)), Math.max(1, Math.round(root.height * density)))
    }

    ShaderEffect {
        anchors.fill: parent
        property var source: snapshot
        property vector2d size: Qt.vector2d(Math.max(1, width), Math.max(1, height))
        property vector2d pixels: Qt.vector2d(snapshot.textureSize.width, snapshot.textureSize.height)
        property real reach: 0.2
        property real radius: Math.max(6, root.height * 0.022)
        property real soften: root.height * Math.max(0.075 * Math.pow(1 - root.presence, 1.3), 0.1 * root.changing)
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/wide_artwork.frag.qsb"
    }

    ParallelAnimation {
        id: dissolve
        property Image incoming: null
        property real from: 0
        property real progress: 1
        NumberAnimation {
            target: dissolve; property: "progress"
            from: 0; to: 1; duration: 1100; easing.type: Easing.InOutSine
        }
        NumberAnimation {
            target: dissolve.incoming; property: "opacity"
            from: dissolve.from; to: 1; duration: 1100; easing.type: Easing.InOutSine
        }
        NumberAnimation {
            target: dissolve.incoming; property: "scale"
            from: dissolve.from < 1 ? 1.05 : 1; to: 1; duration: 1700; easing.type: Easing.OutCubic
        }
        onFinished: {
            const old = incoming === first ? second : first
            old.opacity = 0
            old.source = ""
        }
    }
}
