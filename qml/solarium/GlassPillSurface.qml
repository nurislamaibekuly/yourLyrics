import QtQuick
import QtQuick.Effects

// Reusable capsule surface combining elevation shadows, Solarium Liquid Glass,
// and non-LiquidGlass frosted blur fallback (shared by LyricsPill & VolumePill).
Item {
    id: root

    property Item backdropSource: null
    property bool liquidGlass: true
    property bool dark: true
    property real capturePad: 24
    property real pressScaleAmount: 0.055
    property real pressTranslateAmount: 7.0
    property real pressInflate: 0.0

    readonly property alias glass: glassPlatter
    readonly property alias surfaceItem: pillSurface

    // Soft elevation shadows matching 0 12px 34px rgba(0,0,0,.15), 0 2px 8px rgba(0,0,0,.08)
    SoftShadow {
        anchors.fill: parent
        offsetY: 12
        radius: Math.min(root.width, root.height) / 2
        blur: 34
        spread: 0
        color: "#26000000"
    }

    SoftShadow {
        anchors.fill: parent
        offsetY: 2
        radius: Math.min(root.width, root.height) / 2
        blur: 8
        spread: 0
        color: "#14000000"
    }

    Item {
        id: pillSurface
        anchors.fill: parent

        LiquidGlassView {
            id: glassPlatter
            anchors.fill: parent
            visible: root.liquidGlass && root.backdropSource !== null
            backdropSource: root.backdropSource
            material: "regular"
            dark: root.dark
            cornerRadius: Math.min(width, height) * 0.5
            capturePad: root.capturePad
            pressScaleAmount: root.pressScaleAmount
            pressTranslateAmount: root.pressTranslateAmount
            pressInflate: root.pressInflate
        }

        Rectangle {
            id: pillMask
            anchors.fill: parent
            radius: Math.min(width, height) / 2
            color: "white"
            antialiasing: true
            visible: false
            layer.enabled: true
            layer.smooth: true
        }

        Item {
            anchors.fill: parent
            visible: !root.liquidGlass || root.backdropSource === null
            layer.enabled: visible
            layer.smooth: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: pillMask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }

            ShaderEffectSource {
                readonly property real pad: 24
                x: -pad
                y: -pad
                width: root.width + pad * 2
                height: root.height + pad * 2
                visible: parent.visible && root.backdropSource !== null
                sourceItem: root.backdropSource
                sourceRect: Qt.rect(
                    root.parent.x - pad,
                    root.parent.y - pad,
                    root.width + pad * 2,
                    root.height + pad * 2)
                live: visible
                smooth: true
                layer.enabled: true
                layer.smooth: true
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 0.72
                    blurMax: 32
                    saturation: 0.6
                    autoPaddingEnabled: false
                }
            }

            Rectangle {
                anchors.fill: parent
                color: "#24ffffff"
            }
        }
    }
}
