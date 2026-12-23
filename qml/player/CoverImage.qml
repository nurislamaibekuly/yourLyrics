import QtQuick

// The song's cover, cropped to fill. A new cover melts over the old one once it has
// loaded; until then the old one stays.
Item {
    id: root

    property string source: ""
    readonly property string fallback: "qrc:/shared/fallback.png"
    property int duration: 1150

    // The old cover starts to go.
    signal leaving()

    property int current: 0
    property int pending: -1
    property bool shown: false
    property real progress: 1
    // A new cover is loading or on its way in.
    readonly property bool busy: pending >= 0 || melt.running

    // Straight to the new cover, for when something else melts it in.
    function finish() {
        if (melt.running)
            melt.complete()
    }

    function slot(index) { return index === 0 ? slot0 : slot1 }

    function load() {
        // Skipping quickly through songs: finish this one, then go straight to the latest.
        if (melt.running)
            return
        const url = source.length ? source : fallback
        if (shown && pending < 0 && String(slot(current).source) === url)
            return
        const next = shown ? 1 - current : current
        pending = next
        slot(next).source = url
        settle(next)
    }

    function settle(index) {
        if (index !== pending)
            return
        const image = slot(index)
        if (image.status === Image.Error && String(image.source) !== fallback) {
            image.source = fallback
            return
        }
        if (image.status !== Image.Ready)
            return
        pending = -1
        if (!shown) {
            shown = true
            return
        }
        const same = String(image.source) === String(slot(current).source)
        current = index
        if (same)
            return
        effect.seed = Math.random() * 50
        progress = 0
        leaving()
        melt.restart()
    }

    onSourceChanged: load()
    Component.onCompleted: load()

    NumberAnimation {
        id: melt
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: root.duration
        easing.type: Easing.InOutSine
        onFinished: root.load()
    }

    component Slot: Image {
        property int index
        anchors.fill: parent
        visible: root.current === index && root.progress >= 1
        asynchronous: root.shown
        fillMode: Image.PreserveAspectCrop
        smooth: true
        onStatusChanged: root.settle(index)
        // The share of the picture that PreserveAspectCrop shows.
        readonly property vector2d crop: {
            const picture = implicitWidth / Math.max(1, implicitHeight)
            const box = width / Math.max(1, height)
            return Qt.vector2d(Math.min(1, box / Math.max(0.01, picture)), Math.min(1, picture / Math.max(0.01, box)))
        }
    }

    Slot { id: slot0; index: 0 }
    Slot { id: slot1; index: 1 }

    ShaderEffect {
        id: effect
        anchors.fill: parent
        visible: root.progress < 1
        property real progress: root.progress
        property real seed: 0
        property var from: root.current === 0 ? slot1 : slot0
        property var to: root.current === 0 ? slot0 : slot1
        property vector2d fromCrop: from.crop
        property vector2d toCrop: to.crop
        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
        fragmentShader: "qrc:/shaders/cover_melt.frag.qsb"
    }
}
