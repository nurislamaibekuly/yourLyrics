pragma ComponentBehavior: Bound

import QtQuick

// Software Update modal sheet with automatic full-screen tvOS presentation
// matching SettingsSheet and LyricsSheet.
SheetView {
    id: root

    required property var appWindow

    title: "Software Update"
    maxWidth: 420
    grabber: true
    fitContent: true
    dismissOnTap: true

    property bool tvPresentation: false
    fullScreenContent: tvPresentation ? televisionUpdate : null

    onSheetStateChanged: {
        if (sheetState === "open") {
            tvPresentation = appWindow.effectiveUiStyle === "tvos"
        } else if (sheetState === "closed") {
            tvPresentation = false
        }
    }

    Connections {
        target: root.appWindow
        function onActiveChanged() {
            const tvView = root.fullScreenItem
            if (!root.appWindow.active && tvView)
                tvView.cancelPress()
        }
        function onEffectiveUiStyleChanged() {
            if (root.isOpen && root.tvPresentation !== (root.appWindow.effectiveUiStyle === "tvos"))
                root.dismiss(0)
        }
    }

    function navigate(key, activate, repeat) {
        const tvView = fullScreenItem
        if (tvView)
            tvView.navigate(key, activate, repeat)
    }

    function releaseRemotePress() {
        const tvView = fullScreenItem
        if (tvView)
            tvView.releaseRemotePress()
    }

    function back() {
        const tvView = fullScreenItem
        if (!tvView || !tvView.back())
            dismiss(0)
    }

    readonly property var tvSections: [
        {
            title: "Available Update",
            rows: [
                {
                    label: "yourLyrics " + (updateChecker.version || ""),
                    tvValue: updateChecker.sizeText.length > 0
                        ? updateChecker.sizeText
                        : ("Version " + (updateChecker.version || "")),
                    updateCard: true,
                    noteBlocks: updateCard.noteBlocks
                }
            ]
        },
        {
            title: "Actions",
            rows: [
                {
                    label: updateChecker.actionText,
                    tvValue: "",
                    remoteAction: function () {
                        // Stay open while installing in place to show progress
                        const inPlace = updateChecker.canInstall
                        updateChecker.startUpdate()
                        if (!inPlace)
                            root.dismiss(0)
                    }
                },
                {
                    label: "Remind Me Later",
                    tvValue: "",
                    remoteAction: function () {
                        updateChecker.skipCurrentVersion()
                        root.dismiss(0)
                    }
                },
                {
                    label: "Learn More",
                    tvValue: "",
                    remoteAction: function () {
                        updateChecker.openReleasePage()
                    }
                }
            ]
        }
    ]

    Component {
        id: televisionUpdate
        TvSettingsView {
            theme: root.theme
            headingTitle: "Software Update"
            sections: root.tvSections
            onCloseRequested: root.dismiss(0)
        }
    }

    Item {
        width: parent.width
        implicitHeight: updateCard.implicitHeight + 32

        UpdateCard {
            id: updateCard
            anchors.top: parent.top
            anchors.topMargin: 10
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            theme: root.theme
            isDark: root.isDark
            inkColor: root.inkColor
            accentColor: root.accentColor
            cardColor: root.groupBgColor
            showLater: true
            onUpdateClicked: {
                const inPlace = updateChecker.canInstall
                updateChecker.startUpdate()
                if (!inPlace)
                    root.dismiss(0)
            }
            onLaterClicked: {
                updateChecker.skipCurrentVersion()
                root.dismiss(0)
            }
            onLearnMoreClicked: updateChecker.openReleasePage()
        }
    }
}
