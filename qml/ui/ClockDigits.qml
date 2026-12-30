import QtQuick
import YourLyrics 1.0

// The digits of a big clock: rounded, each as wide as it is drawn, with the colon halfway up.
// They roll when the time changes.
NumericTextItem {
    id: root

    readonly property FontLoader face: FontLoader { source: "qrc:/shared/fonts/SF-Arabic-Rounded.ttf" }

    proportional: true
    trailingAnchor: false
    plusLighter: true
    color: "#ffffff"
    fontFamily: face.name.length ? face.name : "SF Pro Rounded"
    fontWeight: 620
    height: implicitHeight
}
