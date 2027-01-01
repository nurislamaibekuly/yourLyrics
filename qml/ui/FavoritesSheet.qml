import QtQuick

// The starred songs, opened from the star in the player.
SheetView {
    id: root

    title: "Favorites"
    maxWidth: 420
    grabber: true
    fitContent: true
    dismissOnTap: true

    readonly property alias rows: view.rows
    function navigate(key, activate, repeat) { view.navigate(key, activate, repeat) }

    FavoritesView {
        id: view
        sheet: root
        active: root.sheetState === "open"
    }
}
