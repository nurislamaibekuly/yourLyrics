import QtQuick
import "../solarium"

// A row of choices, one of them picked. With Liquid Glass it is the iOS tab bar: a lens
// that lifts, slides and bends what is under it. Without, a lit pill that slides.
Item {
    id: root

    // [{ value, label }], plus whatever `symbol` needs.
    property var options: []
    property int current: 0
    property Item backdropSource: null
    property bool liquidGlass: true
    property bool dark: true
    property real glassAppearance: 0.5
    property string fontFamily: ""
    property real fontSize: 16
    property color inkColor: dark ? "#ffffff" : "#000000"
    property color trackColor: dark ? "#1fffffff" : "#14000000"
    property color pickedColor: dark ? "#3dffffff" : "#ffffff"
    // Drawn before the label; given `tabData` and `tint`.
    property Component symbol: null

    // Above 0, dimmed labels blend with what is behind them; the value is how much the
    // whole control is enlarged, so they stay sharp.
    property real blendScale: 0

    signal picked(var value)

    implicitHeight: 44

    LiquidGlassTabBar {
        anchors.fill: parent
        visible: root.liquidGlass
        backdropSource: root.backdropSource
        dark: root.dark
        glassAppearance: root.glassAppearance
        maxLensAspect: 0
        items: root.options
        currentIndex: root.current
        // The glass turns light or dark at once, so its labels do too.
        contentColor: !root.dark ? "#a6000000" : root.blendScale > 0 ? "#80ffffff" : "#a6ffffff"
        accentColor: root.dark ? "#ffffff" : "#000000"
        tabDelegate: tabLabel
        onSelected: function (index) { root.picked(root.options[index].value) }
    }

    Rectangle {
        id: track
        anchors.fill: parent
        visible: !root.liquidGlass
        radius: height / 2
        color: root.trackColor
        readonly property real segment: (width - 8) / Math.max(1, root.options.length)

        Rectangle {
            x: 4 + root.current * track.segment
            y: 4
            width: track.segment
            height: parent.height - 8
            radius: height / 2
            color: root.pickedColor
            Behavior on x { NumberAnimation { duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1] } }
        }
        Repeater {
            model: root.options
            Item {
                id: segment
                required property var modelData
                required property int index
                x: 4 + index * track.segment
                width: track.segment
                height: track.height
                Loader {
                    anchors.fill: parent
                    sourceComponent: tabLabel
                    onLoaded: {
                        item.tabData = segment.modelData
                        item.tint = Qt.binding(() => segment.index === root.current ? root.inkColor : Qt.alpha(root.inkColor, root.blendScale > 0 && root.dark ? 0.5 : 0.7))
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.picked(segment.modelData.value)
                }
            }
        }
    }

    Component {
        id: tabLabel
        Item {
            id: tab
            property int tabIndex: 0
            property var tabData: null
            property color tint: "#ffffff"
            property bool active: false
            property bool compact: false
            Row {
                readonly property real pixels: 2 * root.blendScale * appSettings.uiScale * Screen.devicePixelRatio
                anchors.centerIn: parent
                spacing: 8
                layer.enabled: root.blendScale > 0 && tab.tint.a < 0.9
                layer.smooth: true
                layer.textureSize: Qt.size(Math.max(1, Math.ceil(width * pixels)), Math.max(1, Math.ceil(height * pixels)))
                layer.effect: BlendEffect {}
                Loader {
                    anchors.verticalCenter: parent.verticalCenter
                    active: root.symbol !== null && tab.tabData !== null
                    visible: active
                    sourceComponent: root.symbol
                    onLoaded: {
                        item.tabData = tab.tabData
                        item.tint = Qt.binding(() => tab.tint)
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: tab.tabData ? tab.tabData.label : ""
                    color: tab.tint
                    font.family: root.fontFamily
                    font.pixelSize: root.fontSize
                    font.weight: Font.DemiBold
                    font.letterSpacing: -0.2
                }
            }
        }
    }
}
