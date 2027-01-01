import QtQuick

// Your week, over the TV's settings.
SheetView {
    id: root

    title: "Your Week"
    maxWidth: 420
    grabber: true
    fitContent: true
    dismissOnTap: true

    readonly property alias week: view.week
    function navigate(key, activate, repeat) { view.navigate(key, activate, repeat) }

    RecapView {
        id: view
        sheet: root
        active: root.sheetState === "open"
    }
}
