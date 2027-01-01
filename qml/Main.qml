import QtCore
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "chrome"
import "lyrics"
import "player"
import "ambient"
import "solarium"
import "ui"

Window {
    id: mainWindow

    readonly property bool isAndroid: Qt.platform.os === "android"
    readonly property bool isAndroidTv: appSettings.isAndroidTv
    width: 1335
    height: 935
    minimumWidth: isAndroid ? 0 : ((uiStyle === "ios" || uiStyle === "auto") ? 360 : uiStyle === "ipados" ? 600 : 800)
    minimumHeight: isAndroid ? 0 : ((uiStyle === "auto" || uiStyle === "ios") ? 360 : 600)
    visible: true
    title: "yourLyrics"
    color: isAndroid ? "#000000" : "transparent"
    flags: isAndroid ? Qt.Window : (Qt.Window | Qt.FramelessWindowHint)

    onClosing: function (close) {
        close.accepted = true
        Qt.quit()
    }

    // Whether you want lyrics. They only show for songs that have some.
    property bool lyricsWanted: session.lyricsVisible
    onLyricsWantedChanged: session.lyricsVisible = lyricsWanted
    // Stays as it was while the next song's lyrics are still being looked up.
    property bool lyricsAvailable: false
    readonly property bool lyricsVisible: lyricsWanted && lyricsAvailable

    function updateLyricsAvailable() {
        if (playerBackend.lyrics.length > 0)
            lyricsAvailable = true
        else if (!playerBackend.lyricsLoading)
            lyricsAvailable = false
    }
    function toggleLyrics() {
        if (lyricsAvailable)
            lyricsWanted = !lyricsWanted
    }
    Connections {
        target: playerBackend
        function onLyricsChanged() { mainWindow.updateLyricsAvailable() }
    }

    // Where you left off: window frame, lyrics view and mini player.
    Settings {
        id: session
        category: "session"
        property int x: 0
        property int y: 0
        property int width: 0
        property int height: 0
        property bool maximized: false
        property bool lyricsVisible: false
        property bool miniPlayer: false
    }
    property bool sessionRestored: false

    function restoreSession() {
        if (!isAndroid && session.width > 0 && session.height > 0) {
            // Only if its title area still lands on a connected screen.
            const cx = session.x + session.width / 2
            const onScreen = Qt.application.screens.some(function (s) {
                return cx >= s.virtualX && cx < s.virtualX + s.width
                    && session.y >= s.virtualY - 10 && session.y < s.virtualY + s.height - 60
            })
            width = Math.max(minimumWidth, session.width)
            height = Math.max(minimumHeight, session.height)
            if (onScreen) {
                x = session.x
                y = session.y
            }
            if (session.maximized)
                showMaximized()
        }
        sessionRestored = true
        if (session.miniPlayer)
            Qt.callLater(setMiniPlayer, true)
    }

    function saveSession() {
        if (!sessionRestored || isAndroid || !visible)
            return
        session.maximized = visibility === Window.Maximized
        if (visibility !== Window.Windowed)
            return
        session.x = x
        session.y = y
        session.width = width
        session.height = height
    }
    Timer { id: sessionSaveTimer; interval: 400; onTriggered: mainWindow.saveSession() }
    onWidthChanged: sessionSaveTimer.restart()
    onHeightChanged: sessionSaveTimer.restart()
    onXChanged: sessionSaveTimer.restart()
    onYChanged: sessionSaveTimer.restart()
    onVisibilityChanged: sessionSaveTimer.restart()
    property bool showPronunciation: false
    property bool showTranslation: false

    readonly property bool hasTtmlPronunciation: {
        const arr = playerBackend.lyrics
        if (!arr || !arr.length) return false
        for (let i = 0; i < arr.length; ++i) {
            if (arr[i] && !arr[i].isCredit && arr[i].pronunciation && arr[i].pronunciation.length > 0)
                return true
        }
        return false
    }
    readonly property bool hasTtmlTranslation: {
        const arr = playerBackend.lyrics
        if (!arr || !arr.length) return false
        for (let i = 0; i < arr.length; ++i) {
            if (arr[i] && !arr[i].isCredit && arr[i].translation && arr[i].translation.length > 0)
                return true
        }
        return false
    }
    readonly property bool explicitSong: {
        const arr = playerBackend.lyrics
        if (!appSettings.explicitBadge || !arr || !arr.length) return false
        for (let i = 0; i < arr.length; ++i) {
            if (arr[i] && !arr[i].isCredit && appSettings.hasProfanity(arr[i].text || ""))
                return true
        }
        return false
    }
    readonly property bool hasTtmlAnnotations: hasTtmlPronunciation || hasTtmlTranslation

    // The music app picker shares the app's menu. While it is open the list follows what plays.
    property bool pickingSource: false
    readonly property var sourcePickerOptions: ({ header: sourceHeader, headerHeight: 80, rowHeight: 50, width: 300, frost: 0.85, popover: true })
    Component {
        id: sourceHeader
        SourceHeader {
            theme: appTheme
            nowPlaying: playerBackend
            ink: appMenuView.inkColor
        }
    }

    // The saved looks, in place of the player's menu.
    function lookItems() {
        const current = appSettings.currentLook
        const items = appSettings.looks.map(function (look) {
            return {
                label: look.name,
                symbol: "qrc:/icons/sym-looks.png",
                checked: look.id === current,
                onSelect: function () { appSettings.applyLook(look.id) }
            }
        })
        if (current.length === 0)
            items.push({ label: "Save this look", symbol: "qrc:/icons/sym-plus.png", onSelect: function () { settingsSheet.saveLook() } })
        return items
    }

    function sourceItems() {
        const chosen = playerBackend.chosenSource
        const pick = function (id) { return function () { playerBackend.chooseSource(id) } }
        const items = playerBackend.sources.map(function (source) {
            return {
                label: source.name,
                detail: source.artist ? source.title + " · " + source.artist : source.title,
                image: "image://appicon/" + encodeURIComponent(source.id),
                symbol: "qrc:/icons/sf-music-note.png",
                playing: source.playing,
                checked: source.id === chosen,
                onSelect: pick(source.id)
            }
        })
        if (chosen.length > 0 && !playerBackend.sources.some(function (source) { return source.id === chosen }))
            items.unshift({
                label: playerBackend.chosenSourceName || chosen,
                detail: "Not playing anything right now",
                image: "image://appicon/" + encodeURIComponent(chosen),
                symbol: "qrc:/icons/sf-music-note.png",
                checked: true,
                onSelect: function () {}
            })
        if (items.length === 0)
            items.push({ label: "No music app open", symbol: "qrc:/icons/sf-music-note.png", disabled: true })
        items.push({
            label: "Automatic",
            detail: "Whichever app is playing",
            symbol: "qrc:/icons/sf-sparkle.png",
            checked: chosen.length === 0,
            onSelect: pick("")
        })
        return items
    }

    // Opens the picker once the list is in, which takes a few hundredths of a second.
    property var sourcePickerOpener: null
    Timer { id: sourceWaitTimer; interval: 250; onTriggered: mainWindow.finishOpeningSources() }
    function whenSourcesReady(open) {
        sourcePickerOpener = open
        playerBackend.watchSources(true)
        if (playerBackend.sources.length > 0)
            finishOpeningSources()
        else
            sourceWaitTimer.restart()
    }
    function finishOpeningSources() {
        const open = sourcePickerOpener
        sourcePickerOpener = null
        sourceWaitTimer.stop()
        if (!open)
            return
        open()
        pickingSource = appMenuView.isOpen
        if (!pickingSource)
            playerBackend.watchSources(false)
    }

    function openSourcePicker(anchor, placement) {
        if (playerBackend.sourcesSupported)
            whenSourcesReady(function () { appMenuView.openAt(anchor, sourceItems(), placement, null, sourcePickerOptions) })
    }

    // From the player's menu, which turns into the picker.
    function showSourcesInMenu() {
        whenSourcesReady(function () { appMenuView.replaceItems(sourceItems(), sourcePickerOptions) })
    }

    // Pointing at the button already asks for the list.
    function prepareSources() {
        if (!playerBackend.sourcesSupported)
            return
        playerBackend.watchSources(true)
        sourceHoverTimer.restart()
    }
    Timer {
        id: sourceHoverTimer
        interval: 4000
        onTriggered: if (!mainWindow.pickingSource && !mainWindow.sourcePickerOpener) playerBackend.watchSources(false)
    }

    Connections {
        target: playerBackend
        ignoreUnknownSignals: true
        function onSourcesChanged() {
            if (mainWindow.sourcePickerOpener && playerBackend.sources.length > 0) {
                mainWindow.finishOpeningSources()
                return
            }
            // Not under a choice that is about to close the menu.
            if (mainWindow.pickingSource && appMenuView.isOpen && !appMenuView.pendingCallback)
                appMenuView.replaceItems(mainWindow.sourceItems())
        }
    }

    Connections {
        target: appMenuView
        function onMenuStateChanged() {
            if (appMenuView.menuState !== "open" && mainWindow.pickingSource) {
                mainWindow.pickingSource = false
                sourceHoverTimer.stop()
                playerBackend.watchSources(false)
            }
        }
    }

    function openTranslateMenu(anchor, placement) {
        if (!hasTtmlAnnotations)
            return
        const items = []
        if (hasTtmlPronunciation) {
            items.push({
                label: showPronunciation ? "Hide pronunciation" : "Show pronunciation",
                icon: "qrc:/icons/pronunciation.svg",
                onSelect: function () {
                    mainWindow.showPronunciation = !mainWindow.showPronunciation
                }
            })
        }
        if (hasTtmlTranslation) {
            items.push({
                label: showTranslation ? "Hide translation" : "Show translation",
                icon: "qrc:/icons/translation.svg",
                onSelect: function () {
                    mainWindow.showTranslation = !mainWindow.showTranslation
                }
            })
        }
        if (items.length > 0)
            appMenuView.openAt(anchor, items, placement)
    }

    Connections {
        target: playerBackend
        function onTrackChanged() {
            mainWindow.showPronunciation = false
            mainWindow.showTranslation = false
        }
    }
    property bool pinned: appSettings.pinned
    property string uiTheme: appSettings.uiTheme // "dark" | "light"
    property string uiStyle: appSettings.uiStyle // "auto" | "macos" | "macos_old" | "ios" | "ipados" | "tvos"
    readonly property bool isLandscape: width > height
    readonly property real uiScale: appSettings.uiScale
    readonly property real uiWidth: width / uiScale
    readonly property real uiHeight: height / uiScale
    readonly property bool isTablet: Math.min(uiWidth, uiHeight) >= 600
    readonly property string effectiveUiStyle: {
        if (uiStyle === "auto") {
            if (isAndroid) {
                if (isAndroidTv)
                    return "tvos"
                if (isLandscape)
                    return isTablet ? "ipados" : "phone_landscape"
                return "ios"
            }
            return isLandscape ? "macos" : "ios"
        }
        // iOS in landscape switches to the two-column phone landscape layout.
        if (uiStyle === "ios" && isLandscape)
            return "phone_landscape"
        // iPad portrait uses the portrait player; landscape keeps two columns.
        if (uiStyle === "ipados" && !isLandscape)
            return "ios"
        return uiStyle
    }
    property bool liquidGlass: appSettings.liquidGlass
    // First-launch Hello onboarding (ui/HelloScreen.qml). helloActive covers the
    // intro and setup; helloMounted also spans its exit while the player reveals.
    property bool helloActive: false
    property bool helloMounted: false
    property real helloRevealProgress: 1
    property bool helloDeferredUpdateCheck: false
    readonly property string helloInitialUiStyle: {
        const styles = ["macos", "macos_old", "tvos", "ios", "ipados"]
        if (styles.indexOf(uiStyle) >= 0) return uiStyle
        if (effectiveUiStyle === "phone_landscape") return "ios"
        return styles.indexOf(effectiveUiStyle) >= 0 ? effectiveUiStyle : "macos"
    }
    property bool playbackSpaceHeld: false
    property bool maximized: visibility === Window.Maximized
    property bool fullscreen: visibility === Window.FullScreen
    property bool flush: isAndroid || maximized || fullscreen
    readonly property real windowCornerRadius: flush ? 0
        : uiStyle === "ipados" ? Math.min(Math.min(width, 460) * 0.08, 64)
        : effectiveUiStyle === "ios" ? Math.min(Math.min(width, 460) * 0.14, 64)
        : appTheme.windowRadius
    // Physical/display corner radius (in window dp): uses Android hardware
    // RoundedCorner radius when available, falling back cleanly on older phones,
    // and mirrors windowCornerRadius on desktop.
    readonly property real displayCornerRadius: isAndroid
        ? (appSettings.displayCornerRadius > 0
            ? appSettings.displayCornerRadius
            : (isAndroidTv ? 0 : Math.min(Math.min(width, 460) * 0.10, 44)))
        : windowCornerRadius
    readonly property bool remoteNavigation: isAndroidTv || effectiveUiStyle === "tvos"
    property bool remoteFocusVisible: isAndroidTv
    property string remotePlayerTarget: "progress"
    property string remoteBottomTarget: "menu"
    property bool backHandled: false
    readonly property bool tvSettingsOpen: (settingsSheet.visible && settingsSheet.fullScreen)
        || (lyricsSheet.visible && lyricsSheet.fullScreen)
        || (updateSheet.visible && updateSheet.fullScreen)
    readonly property bool showPlayerRemoteFocus: remoteNavigation && remoteFocusVisible
        && !controlsIdle && !anySheetOpen && !appAlertView.visible && !appMenuView.visible
        && !lyricsColumn.browsing

    function isRemoteSelectKey(key) {
        return key === Qt.Key_Enter || key === Qt.Key_Return || key === Qt.Key_Select
    }

    function dismissTopOverlay() {
        if (appAlertView.isOpen)
            appAlertView.cancel()
        else if (appMenuView.isOpen)
            appMenuView.close()
        else if (updateSheet.isOpen)
            updateSheet.back()
        else if (shareLyricsSheet.isOpen)
            shareLyricsSheet.dismiss(0)
        else if (recapSheet.isOpen)
            recapSheet.dismiss(0)
        else if (favoritesSheet.isOpen)
            favoritesSheet.dismiss(0)
        else if (settingsSheet.isOpen)
            settingsSheet.back()
        else if (lyricsSheet.isOpen)
            lyricsSheet.back()
        else
            return false
        return true
    }

    function navigatePlayer(key, accept, repeat) {
        const tvStyle = effectiveUiStyle === "tvos"
        const lyricsAvailable = tvStyle || effectiveUiStyle === "macos" || oldMacStyle || effectiveUiStyle === "ipados"
        if (remotePlayerTarget === "singLevel") {
            navigateSingLevel(key, accept, repeat)
            return
        }
        const topRow = remotePlayerTarget === "menu" || remotePlayerTarget === "sing"
        if (tvStyle && key === Qt.Key_Up && remotePlayerTarget === "progress") {
            remotePlayerTarget = "menu"
        } else if (tvStyle && key === Qt.Key_Down && topRow) {
            remotePlayerTarget = "progress"
        } else if (key === Qt.Key_Up) {
            if (tvStyle && topRow) {
                if (remotePlayerTarget === "sing" && singControl.shown && singControl.active && !repeat)
                    remotePlayerTarget = "singLevel"
                else if (!repeat)
                    startBrowsing(0)
                return
            }
            if (remotePlayerTarget !== "progress")
                remoteBottomTarget = remotePlayerTarget
            remotePlayerTarget = "progress"
        } else if (key === Qt.Key_Down && remotePlayerTarget === "progress") {
            remotePlayerTarget = tvStyle
                ? (remoteBottomTarget === "info" || (remoteBottomTarget === "translation" && hasTtmlAnnotations)
                    ? remoteBottomTarget : "lyrics")
                : (lyricsAvailable ? remoteBottomTarget : "menu")
        } else if (key === Qt.Key_Left || key === Qt.Key_Right) {
            if (remotePlayerTarget === "progress") {
                if (playerBackend.controlsAvailable && playerBackend.duration > 0) {
                    const delta = key === Qt.Key_Left ? -10 : 10
                    playerBackend.seek(Math.max(0, Math.min(playerBackend.duration, playerBackend.position + delta)))
                }
            } else if (tvStyle) {
                const row = topRow ? (singControl.shown ? ["sing", "menu"] : ["menu"])
                    : (hasTtmlAnnotations ? ["info", "lyrics", "translation"] : ["info", "lyrics"])
                const at = row.indexOf(remotePlayerTarget) + (key === Qt.Key_Right ? 1 : -1)
                remotePlayerTarget = row[Math.max(0, Math.min(row.length - 1, at))]
            } else {
                remotePlayerTarget = lyricsAvailable && key === Qt.Key_Left ? "lyrics" : "menu"
            }
        } else if (accept && !repeat) {
            switch (remotePlayerTarget) {
            case "progress":
                if (playerBackend.controlsAvailable)
                    playerBackend.togglePlay()
                break
            case "lyrics":
                toggleLyrics()
                break
            case "info":
                lyricsSheet.present()
                break
            case "sing":
                if (singControl.shown) {
                    singControl.toggled(!singControl.active)
                    // Straight on to the level once it is on.
                    if (singControl.active)
                        remotePlayerTarget = "singLevel"
                }
                break
            case "translation":
                openTranslateMenu(lyricsPill.translationControl, "top-end")
                appMenuView.moveSelection(1)
                break
            default:
                playerColumn.openPlayerMenu()
                appMenuView.moveSelection(1)
            }
        }
    }

    // Picking a line to play from, as on the Apple TV.
    function startBrowsing(direction) {
        if (effectiveUiStyle !== "tvos" || !lyricsVisible || !lyricsColumn.browse(direction))
            return false
        remotePlayerTarget = "progress"
        return true
    }

    function navigateLyrics(key, accept, repeat) {
        ambientTimer.rearm()
        if (key === Qt.Key_Up || key === Qt.Key_Down) {
            lyricsColumn.browse(key === Qt.Key_Up ? -1 : 1)
        } else if (repeat) {
            return
        } else if (accept) {
            lyricsColumn.playPickedLine()
        } else {
            lyricsColumn.endBrowse()
            if (key === Qt.Key_Left || key === Qt.Key_Right)
                wakeIosControls()
        }
    }

    // Sing mode's level with the remote: up and down change it, anything else is done.
    function navigateSingLevel(key, accept, repeat) {
        const step = key === Qt.Key_Up ? 0.05 : key === Qt.Key_Down ? -0.05 : 0
        if (step < 0 && singControl.clampedLevel <= 0.001) {
            // Already at the bottom: a new press moves on down to the button.
            if (!repeat)
                leaveSingLevel()
        } else if (step !== 0) {
            singControl.levelEdited(Math.max(0, Math.min(1, singControl.clampedLevel + step)))
        } else if (!repeat) {
            leaveSingLevel()
        }
    }

    function leaveSingLevel() {
        if (remotePlayerTarget !== "singLevel")
            return false
        remotePlayerTarget = "sing"
        singControl.settleLevel()
        return true
    }

    onTvosControlsIdleChanged: if (tvosControlsIdle) leaveSingLevel()

    onHasTtmlAnnotationsChanged: {
        if (!hasTtmlAnnotations && remotePlayerTarget === "translation")
            remotePlayerTarget = "lyrics"
    }

    onEffectiveUiStyleChanged: {
        appSettings.setEffectiveUiStyle(effectiveUiStyle)
        remotePlayerTarget = "progress"
        remoteBottomTarget = "menu"
    }

    readonly property real sheetProgress: Math.max(
        settingsSheet.progress,
        lyricsSheet.progress,
        updateSheet.progress,
        recapSheet.progress,
        favoritesSheet.progress,
        shareLyricsSheet.progress
    )
    readonly property bool anySheetOpen: settingsSheet.sheetState !== "closed"
        || lyricsSheet.sheetState !== "closed"
        || updateSheet.sheetState !== "closed"
        || shareLyricsSheet.sheetState !== "closed"
        || recapSheet.sheetState !== "closed"
        || favoritesSheet.sheetState !== "closed"
    property bool controlsIdle: false
    readonly property bool iosControlsIdle: controlsIdle && effectiveUiStyle === "ios"
    readonly property bool landscapeIdle: controlsIdle && effectiveUiStyle === "phone_landscape"
    readonly property bool tvosControlsIdle: controlsIdle && effectiveUiStyle === "tvos"
    // macOS 15: the buttons come with the pointer and leave 3 s after it stops.
    readonly property bool oldMacStyle: effectiveUiStyle === "macos_old"
    readonly property bool oldMacIdle: controlsIdle && oldMacStyle
    // The layouts without a star beside the title.
    readonly property var favoriteMenuItems: {
        if (!oldMacStyle && effectiveUiStyle !== "tvos" && appSettings.starShown || playerBackend.artist.length === 0)
            return []
        const on = (favorites.revision, favorites.has(playerBackend.title, playerBackend.artist))
        return [{ label: on ? "Undo favorite" : "Favorite", symbol: "qrc:/icons/sym-star.png",
                  onSelect: function () { favorites.toggleCurrent() } }]
    }
    // It has no buttons around the window, so what those do is in the menu.
    readonly property var oldMacMenuItems: {
        if (!oldMacStyle)
            return []
        const items = []
        if (hasTtmlPronunciation)
            items.push({ label: showPronunciation ? "Hide pronunciation" : "Show pronunciation",
                         symbol: "qrc:/icons/sym-pronounce.png",
                         onSelect: function () { mainWindow.showPronunciation = !mainWindow.showPronunciation } })
        if (hasTtmlTranslation)
            items.push({ label: showTranslation ? "Hide translation" : "Show translation",
                         symbol: "qrc:/icons/translation.svg",
                         onSelect: function () { mainWindow.showTranslation = !mainWindow.showTranslation } })
        if (singMode.available && appSettings.singButton)
            items.push({ label: singMode.enabled ? "Stop singing" : "Sing",
                         symbol: "qrc:/icons/sf-music-mic.png",
                         onSelect: function () { singControl.toggled(!singMode.enabled) } })
        return items
    }
    // The macOS 15 player keeps its title and progress bar, and iPhone landscape its whole column.
    readonly property bool immersiveIdle: controlsIdle && playerColumn.bleedArtwork && !oldMacStyle
        && effectiveUiStyle !== "phone_landscape"
    // Without lyrics the AirPlay icon (in the volume pill on macOS) goes away with any artwork.
    readonly property bool airplayIdle: controlsIdle && (effectiveUiStyle === "ipados" || effectiveUiStyle === "macos")
    // Immersive artwork on its own hides everything else too, except while paused.
    readonly property bool controlsIdleEligible: (((effectiveUiStyle === "ios" || effectiveUiStyle === "phone_landscape") && lyricsVisible)
        || effectiveUiStyle === "tvos"
        || (oldMacStyle && !miniPlayer && !helloMounted)
        || ((effectiveUiStyle === "ipados" || effectiveUiStyle === "macos") && !lyricsVisible && playerBackend.playing && !miniPlayer && !helloMounted))
        && !appMenuView.isOpen
        && !anySheetOpen
        && !playerColumn.menuOpen
        && !appAlertView.isOpen

    function wakeIosControls() {
        ambientTimer.rearm()
        if (controlsIdle)
            controlsIdle = false
        if (controlsIdleEligible)
            controlsIdleTimer.restart()
        else
            controlsIdleTimer.stop()
    }

    // Over the lyrics, the iPhone styles follow Apple Music: the controls leave after 4 s without
    // a touch, or at once on scrolling ahead. Scrolling back brings them in again, and so does a
    // tap beside the lyrics or where they were. Nothing else does, so a touch only restarts the wait.
    readonly property bool phoneLyrics: (effectiveUiStyle === "ios" || effectiveUiStyle === "phone_landscape") && lyricsVisible
    property int phoneIdleWait: 4000
    function noteActivity() {
        if (!phoneLyrics) {
            wakeIosControls()
            return
        }
        ambientTimer.rearm()
        phoneIdleWait = 4000
        if (controlsIdleEligible && !controlsIdle)
            controlsIdleTimer.restart()
    }
    function lyricsScrolled(forward) {
        if (!phoneLyrics)
            return
        if (!forward)
            wakeIosControls()
        else if (controlsIdleEligible && !helloActive)
            controlsIdle = true
    }
    Connections {
        target: singMode
        // A little longer to set the level.
        function onEnabledChanged() {
            if (singMode.enabled && mainWindow.phoneLyrics && !mainWindow.controlsIdle) {
                mainWindow.phoneIdleWait = 5000
                controlsIdleTimer.restart()
            }
        }
    }

    onControlsIdleEligibleChanged: {
        if (!controlsIdleEligible) {
            controlsIdleTimer.stop()
            controlsIdle = false
        } else {
            controlsIdleTimer.restart()
        }
    }

    Timer {
        id: controlsIdleTimer
        interval: mainWindow.phoneLyrics ? mainWindow.phoneIdleWait : mainWindow.oldMacStyle ? 3000 : 2500
        running: mainWindow.controlsIdleEligible && !mainWindow.controlsIdle && !mainWindow.helloActive
        onTriggered: {
            // Still holding a slider.
            if (pressWatcher.active)
                restart()
            else if (mainWindow.controlsIdleEligible)
                mainWindow.controlsIdle = true
        }
    }

    // Ambient mode: a full-window scene with one lyric line at a time.
    property bool ambientOpen: false
    readonly property bool ambientAllowed: !miniPlayer && !helloMounted && !helloActive && !anySheetOpen
        && !appMenuView.isOpen && !playerColumn.menuOpen && !appAlertView.isOpen
    // The player steps back while a scene opens and comes back as it closes, like after Hello.
    property real playerPresence: 1
    readonly property real playerReveal: Math.min(helloRevealProgress, playerPresence)
    NumberAnimation {
        id: playerLeave
        target: mainWindow; property: "playerPresence"; to: 0; duration: 420
        easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
    }
    SequentialAnimation {
        id: playerReturn
        PauseAnimation { duration: 140 }
        NumberAnimation {
            target: mainWindow; property: "playerPresence"; to: 1; duration: 900
            easing.type: Easing.BezierSpline; easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1]
        }
    }
    // A sync link was opened. Whoever made it could follow along, so it never joins unasked.
    Connections {
        target: deviceSync
        function onLinkOpened(code, server) {
            appAlertView.confirm("Sync with this device?",
                "Devices with this code can see your song and use your player."
                    + (server.length > 0 ? " It uses the server " + server.replace("https://", "") + "." : ""),
                {
                    confirmText: "Sync",
                    cancelText: "Cancel",
                    onConfirm: function () { deviceSync.joinAt(code, server) }
                })
        }
    }
    function openAmbient() {
        if (miniPlayer || helloMounted || anySheetOpen)
            return
        ambientOpen = true
    }
    function closeAmbient() {
        if (!ambientOpen)
            return
        ambientOpen = false
        wakeIosControls()
    }
    onAmbientAllowedChanged: ambientTimer.rearm()
    onAmbientOpenChanged: {
        playerLeave.stop()
        playerReturn.stop()
        if (ambientOpen) playerLeave.start()
        else playerReturn.start()
        windowController.setKeepAwake(ambientOpen)
        ambientTimer.rearm()
    }
    // A new song or a sheet from elsewhere must not leave it open over a hidden window.
    Timer {
        id: ambientTimer
        readonly property bool wanted: appSettings.ambientMinutes > 0 && mainWindow.ambientAllowed
            && !mainWindow.ambientOpen && playerBackend.playing
        interval: Math.max(1, appSettings.ambientMinutes) * 60000
        onWantedChanged: rearm()
        onIntervalChanged: rearm()
        onTriggered: if (wanted && !pressWatcher.active) mainWindow.openAmbient()
        function rearm() {
            if (wanted) restart()
            else stop()
        }
    }

    onUiThemeChanged: { console.log("[app] uiTheme -> " + uiTheme); appSettings.uiTheme = uiTheme }
    onUiStyleChanged: {
        appSettings.uiStyle = uiStyle
        if (!isAndroid) Qt.callLater(applyWindowStyle)
    }
    function applyWindowStyle() { windowController.applyStyle(mainWindow, uiStyle) }
    onLiquidGlassChanged: { console.log("[app] liquidGlass -> " + liquidGlass); appSettings.liquidGlass = liquidGlass }
    onActiveChanged: if (!active) {
        playbackSpaceHeld = false
        backHandled = false
    }

    function toggleFullscreen() {
        if (mainWindow.visibility === Window.FullScreen)
            mainWindow.showNormal()
        else
            mainWindow.showFullScreen()
    }

    function setPinned(enabled) {
        const next = Boolean(enabled)
        console.log("[window] setPinned -> " + next)
        pinned = next
        appSettings.pinned = next
        const previousVisibility = visibility
        let nextFlags = isAndroid ? Qt.Window : (Qt.Window | Qt.FramelessWindowHint)
        if (next)
            nextFlags |= Qt.WindowStaysOnTopHint
        if (flags !== nextFlags) {
            flags = nextFlags
            if (previousVisibility === Window.FullScreen) showFullScreen()
            else if (previousVisibility === Window.Maximized) showMaximized()
            else show()
        }
    }

    Component.onCompleted: {
        updateLyricsAvailable()
        if (!appSettings.helloSeen) {
            helloActive = true
            helloMounted = true
            helloRevealProgress = 0
        }
        appSettings.setEffectiveUiStyle(effectiveUiStyle)
        if (!isAndroid) Qt.callLater(applyWindowStyle)
        if (pinned)
            setPinned(true)
        if (appSettings.helloSeen)
            restoreSession()
        else
            sessionRestored = true
    }

    Timer {
        id: startupUpdateCheckTimer
        interval: 3000
        running: true
        repeat: false
        onTriggered: {
            if (mainWindow.helloActive) {
                mainWindow.helloDeferredUpdateCheck = true
                return
            }
            updateChecker.check(false)
        }
    }

    // Brings a new version up by itself, at most once a day and never over something else.
    function offerUpdate() {
        if (helloActive || miniPlayer || ambientOpen || anySheetOpen || appMenuView.isOpen || appAlertView.isOpen
                || !updateChecker.reminderDue())
            return
        updateChecker.remindLater()
        updateSheet.present()
    }
    // Left open for days, the app still hears about new versions.
    Timer {
        interval: 15 * 60 * 1000
        running: !mainWindow.helloActive
        repeat: true
        onTriggered: {
            mainWindow.offerUpdate()
            updateChecker.checkIfStale()
        }
    }

    function applyHelloSettings(settings) {
        liquidGlass = settings.liquidGlass
        uiTheme = settings.theme
        // Keep "auto" when the preselected (resolved) style was left as is.
        if (uiStyle !== "auto" || settings.uiStyle !== helloInitialUiStyle)
            uiStyle = settings.uiStyle
        appSettings.glassAppearance = settings.glassAppearance
        appSettings.fontFamily = settings.fontFamily
        appSettings.lyricsWeight = settings.lyricsWeight
        appSettings.lineBlur = settings.lineBlur
        appSettings.lineScale = settings.lineScale
        appSettings.animatedCovers = settings.animatedCovers
        appSettings.bleedArtwork = settings.bleedArtwork
        appSettings.backdropPulse = settings.backdropPulse
        if (settings.source !== undefined)
            playerBackend.chooseSource(settings.source)
    }

    function beginHelloReveal() {
        appSettings.helloSeen = true
        helloActive = false
        helloRevealAnimation.start()
        shell.forceActiveFocus()
        if (helloDeferredUpdateCheck) {
            helloDeferredUpdateCheck = false
            helloUpdateCheckTimer.start()
        }
    }

    // TEMP debug shot hook
    Timer {
        id: tempShotTimer
        interval: 4500
        running: Qt.application.arguments.indexOf("--shot") >= 0 && !mainWindow.helloActive
        onTriggered: {
            const idx = Qt.application.arguments.indexOf("--shot")
            const path = Qt.application.arguments[idx + 1] || "/tmp/shot.png"
            shell.grabToImage(function(result) { result.saveToFile(path); Qt.quit() })
        }
    }

    // The player scales and sharpens in as the Hello overlay zooms away.
    SequentialAnimation {
        id: helloRevealAnimation
        PauseAnimation { duration: 140 }
        NumberAnimation {
            target: mainWindow
            property: "helloRevealProgress"
            from: 0
            to: 1
            duration: 900
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.16, 1, 0.3, 1, 1, 1]
        }
    }

    Timer {
        id: helloUpdateCheckTimer
        interval: 1200
        onTriggered: updateChecker.check(false)
    }

    // A layer.effect item's own opacity/scale are ignored, so they go on a child.
    component HelloRevealEffect: Item {
        property var source
        property real progress: 1
        MultiEffect {
            anchors.fill: parent
            source: parent.source
            visible: parent.progress > 0
            opacity: parent.progress
            scale: 0.94 + 0.06 * parent.progress
            blurEnabled: true
            blurMax: 48
            blur: 0.75 * (1 - parent.progress)
        }
    }

    Connections {
        target: updateChecker
        function onCheckFinished(manual, ok, available) {
            if (!ok) {
                if (manual) {
                    appAlertView.open({
                        title: "Couldn't Check for Updates",
                        message: "Unable to reach GitHub Releases. Check your internet connection and try again.",
                        actions: ["OK"]
                    })
                }
                return
            }
            if (!available) {
                if (manual) {
                    appAlertView.open({
                        title: "You're Up to Date",
                        message: "yourLyrics " + updateChecker.currentVersion + " is the latest version.",
                        actions: ["OK"]
                    })
                }
                return
            }
            if (manual) {
                if (settingsSheet.isOpen)
                    settingsSheet.showUpdate()
                else
                    updateSheet.present()
            } else {
                mainWindow.offerUpdate()
            }
        }
    }

    Connections {
        target: appSettings
        function onUiThemeChanged() {
            if (mainWindow.uiTheme !== appSettings.uiTheme)
                mainWindow.uiTheme = appSettings.uiTheme
        }
        function onUiStyleChanged() {
            if (mainWindow.uiStyle !== appSettings.uiStyle)
                mainWindow.uiStyle = appSettings.uiStyle
        }
        function onLiquidGlassChanged() {
            if (mainWindow.liquidGlass !== appSettings.liquidGlass)
                mainWindow.liquidGlass = appSettings.liquidGlass
        }
        function onPinnedChanged() {
            if (mainWindow.pinned !== appSettings.pinned)
                mainWindow.setPinned(appSettings.pinned)
        }
    }

    function resolvedFontFamily(id) {
        const sf = sfRegular.name.length > 0 ? sfRegular.name : "SF Pro Display"
        if (id.startsWith("family:") && appSettings.hasFont(id.slice(7)))
            return id.slice(7)
        switch (id) {
        case "system": return ".AppleSystemUIFont"
        case "rounded": return "SF Pro Rounded"
        case "serif": return "Georgia"
        case "mono": return "SF Mono"
        default: return sf
        }
    }

    // Bundle SF Pro Display; FontLoader names can differ between platforms,
    // so the first loaded face supplies the family name.
    FontLoader { id: sfRegular; source: "qrc:/shared/fonts/SF-Pro-Display-Regular.otf" }
    FontLoader { id: sfMedium; source: "qrc:/shared/fonts/SF-Pro-Display-Medium.otf" }
    FontLoader { id: sfSemibold; source: "qrc:/shared/fonts/SF-Pro-Display-Semibold.otf" }
    FontLoader { id: sfBold; source: "qrc:/shared/fonts/SF-Pro-Display-Bold.otf" }
    FontLoader { id: sfHeavy; source: "qrc:/shared/fonts/SF-Pro-Display-Heavy.otf" }
    FontLoader { id: sfArabic; source: "qrc:/shared/fonts/SF-Arabic.ttf" }

    // Backdrop pinned behind the desktop icons, one window per screen
    Loader {
        active: appSettings.desktopWallpaper && wallpaperHost.supported
            && Qt.platform.os !== "android" && Qt.platform.os !== "ios"
        sourceComponent: WallpaperWindows {
            nowPlaying: playerBackend
            theme: appTheme
        }
    }

    // The current line on top of other apps. It can be dragged while yourLyrics is in front.
    Loader {
        active: appSettings.floatingLyrics && wallpaperHost.supported && !mainWindow.isAndroid
        sourceComponent: FloatingLyrics {
            nowPlaying: playerBackend
            theme: appTheme
            showPronunciation: mainWindow.showPronunciation
            showTranslation: mainWindow.showTranslation
            movable: Qt.application.state === Qt.ApplicationActive
            placing: movable && settingsSheet.placingFloatingLyrics
        }
    }

    // Mini player (desktop): swaps the main window for a small always-on-top one.
    property bool miniPlayer: false
    onMiniPlayerChanged: if (miniPlayer) ambientOpen = false
    function setMiniPlayer(on) {
        if (on === miniPlayer || isAndroid)
            return
        miniPlayer = on
        session.miniPlayer = on
        if (on) {
            hide()
        } else {
            show()
            raise()
            requestActivate()
        }
    }
    Shortcut {
        sequence: "Ctrl+Shift+M"
        context: Qt.ApplicationShortcut
        onActivated: mainWindow.setMiniPlayer(!mainWindow.miniPlayer)
    }
    Loader {
        active: mainWindow.miniPlayer
        sourceComponent: MiniPlayer {
            id: miniWindow
            Component.onCompleted: place(mainWindow)
            nowPlaying: playerBackend
            theme: appTheme
            visible: true
            showPronunciation: mainWindow.showPronunciation
            showTranslation: mainWindow.showTranslation
            explicit: mainWindow.explicitSong
            lyricsAvailable: mainWindow.lyricsAvailable
            onExpandRequested: Qt.callLater(mainWindow.setMiniPlayer, false)
            onSourcesRequested: function (anchor) {
                mainWindow.whenSourcesReady(function () { miniWindow.showMenu(anchor, mainWindow.sourceItems()) })
            }
        }
    }

    function replayHello() {
        settingsSheet.dismiss(0)
        helloRevealAnimation.stop()
        helloRevealProgress = 0
        helloActive = true
        helloMounted = true
    }

    Theme {
        id: appTheme
        arabicFontFamily: sfArabic.name.length ? sfArabic.name : "SF Arabic"
        fontFamily: mainWindow.resolvedFontFamily(appSettings.fontFamily)
    }

    SmoothRect {
        id: windowMask
        anchors.fill: parent
        radius: mainWindow.windowCornerRadius
        color: "white"
        antialiasing: true
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    Rectangle {
        id: shell
        objectName: "windowKeyboardRoot"
        anchors.fill: parent
        focus: true
        // Its corners come from windowMask.
        color: "#000000"
        layer.enabled: !mainWindow.flush
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: windowMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }

        Keys.onPressed: function (event) {
            const wasIdle = mainWindow.controlsIdle
            const accept = mainWindow.isRemoteSelectKey(event.key)
            const direction = event.key === Qt.Key_Up || event.key === Qt.Key_Down
                || event.key === Qt.Key_Left || event.key === Qt.Key_Right
            const onPlayer = !mainWindow.anySheetOpen && !appAlertView.visible && !appMenuView.visible

            // In ambient mode Space still plays and pauses; anything else closes it.
            if (mainWindow.ambientOpen && event.key !== Qt.Key_MediaTogglePlayPause && event.key !== Qt.Key_MediaPlay
                    && event.key !== Qt.Key_MediaPause && event.key !== Qt.Key_MediaPrevious
                    && event.key !== Qt.Key_MediaNext) {
                event.accepted = true
                if (event.isAutoRepeat)
                    return
                if (event.key === Qt.Key_Space) {
                    if (playerBackend.controlsAvailable) playerBackend.togglePlay()
                } else if (event.key !== Qt.Key_Shift && event.key !== Qt.Key_Control
                        && event.key !== Qt.Key_Alt && event.key !== Qt.Key_Meta) {
                    mainWindow.backHandled = event.key === Qt.Key_Back
                    mainWindow.closeAmbient()
                }
                return
            }

            // Hardware media keys on TV / Bluetooth remotes
            if (event.key === Qt.Key_MediaTogglePlayPause && !event.isAutoRepeat) {
                if (playerBackend.controlsAvailable) playerBackend.togglePlay()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_MediaPlay && !event.isAutoRepeat) {
                if (playerBackend.controlsAvailable) playerBackend.play()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_MediaPause && !event.isAutoRepeat) {
                if (playerBackend.controlsAvailable) playerBackend.pause()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_MediaPrevious && !event.isAutoRepeat) {
                if (playerBackend.controlsAvailable) playerBackend.previous()
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_MediaNext && !event.isAutoRepeat) {
                if (playerBackend.controlsAvailable) playerBackend.next()
                event.accepted = true
                return
            }

            // Picking a line keeps the remote until it is played or left.
            const back = event.key === Qt.Key_Escape || event.key === Qt.Key_Back
            if (onPlayer && lyricsColumn.browsing && (accept || direction || back)) {
                mainWindow.remoteFocusVisible = true
                if (back)
                    mainWindow.backHandled = event.key === Qt.Key_Back
                mainWindow.navigateLyrics(event.key, accept, event.isAutoRepeat)
                event.accepted = true
                return
            }

            // Inactive TV remote shortcuts:
            // - Up goes into the lyrics (tvOS layout).
            // - Left / Right skip previous / next track WITHOUT waking controls from inactive.
            // - Center button toggles play/pause, wakes controls, and focuses the playback slider.
            if (mainWindow.remoteNavigation && onPlayer && wasIdle) {
                if (event.key === Qt.Key_Up && !event.isAutoRepeat && mainWindow.startBrowsing(-1)) {
                    mainWindow.remoteFocusVisible = true
                    ambientTimer.rearm()
                    event.accepted = true
                    return
                }
                if (event.key === Qt.Key_Left || event.key === Qt.Key_Right) {
                    if (!event.isAutoRepeat && playerBackend.controlsAvailable) {
                        if (event.key === Qt.Key_Left) playerBackend.previous()
                        else playerBackend.next()
                    }
                    event.accepted = true
                    return
                }
                if (accept) {
                    if (!event.isAutoRepeat) {
                        mainWindow.remoteFocusVisible = true
                        mainWindow.remotePlayerTarget = "progress"
                        mainWindow.wakeIosControls()
                        if (playerBackend.controlsAvailable)
                            playerBackend.togglePlay()
                    }
                    event.accepted = true
                    return
                }
            }

            if (mainWindow.remoteNavigation && (accept || direction))
                mainWindow.wakeIosControls()
            else
                mainWindow.noteActivity()
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) {
                if (event.key === Qt.Key_Back && mainWindow.backHandled) {
                    event.accepted = true
                    return
                }
                if (mainWindow.dismissTopOverlay() || mainWindow.leaveSingLevel()) {
                    mainWindow.backHandled = event.key === Qt.Key_Back
                    event.accepted = true
                    return
                }
            }
            if (mainWindow.remoteNavigation && (accept || direction)) {
                event.accepted = true
                mainWindow.remoteFocusVisible = true
                if (appAlertView.visible) {
                    appAlertView.navigate(event.key, accept && !event.isAutoRepeat)
                } else if (appMenuView.isOpen) {
                    appMenuView.navigate(event.key, accept && !event.isAutoRepeat)
                } else if (updateSheet.isOpen) {
                    updateSheet.navigate(event.key, accept, event.isAutoRepeat)
                } else if (recapSheet.isOpen) {
                    recapSheet.navigate(event.key, accept, event.isAutoRepeat)
                } else if (favoritesSheet.isOpen) {
                    favoritesSheet.navigate(event.key, accept, event.isAutoRepeat)
                } else if (settingsSheet.isOpen) {
                    settingsSheet.navigate(event.key, accept, event.isAutoRepeat)
                } else if (lyricsSheet.isOpen) {
                    lyricsSheet.navigate(event.key, accept, event.isAutoRepeat)
                } else if (!mainWindow.anySheetOpen && !appMenuView.visible) {
                    mainWindow.navigatePlayer(event.key, accept, event.isAutoRepeat)
                }
                return
            }
            if (event.key !== Qt.Key_Space || event.modifiers !== Qt.NoModifier)
                return
            if (appAlertView.isOpen || playerColumn.menuOpen || mainWindow.anySheetOpen)
                return
            event.accepted = true
            if (event.isAutoRepeat || mainWindow.playbackSpaceHeld)
                return
            mainWindow.playbackSpaceHeld = true
            if (playerBackend.controlsAvailable)
                playerBackend.togglePlay()
        }

        Keys.onReleased: function (event) {
            if (updateSheet.isOpen && updateSheet.fullScreenItem && mainWindow.isRemoteSelectKey(event.key)) {
                if (!event.isAutoRepeat)
                    updateSheet.releaseRemotePress()
                event.accepted = true
                return
            }
            if (settingsSheet.isOpen && settingsSheet.fullScreenItem && mainWindow.isRemoteSelectKey(event.key)) {
                if (!event.isAutoRepeat)
                    settingsSheet.releaseRemotePress()
                event.accepted = true
                return
            }
            if (lyricsSheet.isOpen && lyricsSheet.fullScreenItem && mainWindow.isRemoteSelectKey(event.key)) {
                if (!event.isAutoRepeat)
                    lyricsSheet.releaseRemotePress()
                event.accepted = true
                return
            }
            if (mainWindow.backHandled && event.key === Qt.Key_Back) {
                if (!event.isAutoRepeat)
                    mainWindow.backHandled = false
                event.accepted = true
                return
            }
            if (event.key !== Qt.Key_Space || !mainWindow.playbackSpaceHeld)
                return
            if (event.isAutoRepeat) {
                event.accepted = true
                return
            }
            mainWindow.playbackSpaceHeld = false
            event.accepted = true
        }

        // App-wide UI scale (Settings > UI Scaling). Content lays out in a
        // logical size of window / uiScale and is scaled back up to fill the
        // window; window resize handles stay in window coordinates.
        Item {
            id: uiScaleRoot
            width: shell.width / mainWindow.uiScale
            height: shell.height / mainWindow.uiScale
            scale: mainWindow.uiScale
            transformOrigin: Item.TopLeft

            SmoothRect {
                id: pageMask
                anchors.fill: parent
                radius: mainWindow.displayCornerRadius > 0
                    ? mainWindow.displayCornerRadius / mainWindow.uiScale
                    : 12 * mainWindow.sheetProgress
                color: "white"
                antialiasing: true
                visible: false
                layer.enabled: true
                layer.smooth: true
            }

            Item {
                id: menuBackdropRoot
                anchors.fill: parent

                Item {
                    id: sceneRoot
                    anchors.fill: parent
                    enabled: !mainWindow.anySheetOpen && !mainWindow.ambientOpen
                    // Nothing to draw under a scene that covers it.
                    visible: !ambientView.covers
                    layer.enabled: mainWindow.sheetProgress > 0.001 || mainWindow.tvSettingsOpen
                    layer.smooth: true
                    layer.effect: mainWindow.tvSettingsOpen ? tvBlur : sheetCorners
                    Component {
                        id: tvBlur
                        TvBlur { strength: Math.max(settingsSheet.fullScreenOpacity, lyricsSheet.fullScreenOpacity, updateSheet.fullScreenOpacity) }
                    }
                    Component {
                        id: sheetCorners
                        MultiEffect {
                            maskEnabled: true
                            autoPaddingEnabled: false
                            maskSource: pageMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                    }
                    transform: [
                        Scale {
                            origin.x: sceneRoot.width * 0.5
                            origin.y: 0
                            xScale: 1.0 - 0.08 * mainWindow.sheetProgress
                            yScale: 1.0 - 0.08 * mainWindow.sheetProgress
                        },
                        Translate {
                            y: 8.0 * mainWindow.sheetProgress
                        }
                    ]

                    // What the glass controls refract: the backdrop, and the immersive picture on it.
                    Item {
                        id: scenery
                        objectName: "scenery"
                        anchors.fill: parent

                        Backdrop {
                            id: backdrop
                            objectName: "backdrop"
                            anchors.fill: parent
                            uiStyle: mainWindow.effectiveUiStyle
                            controlsShown: !mainWindow.tvosControlsIdle
                            forcePortrait: mainWindow.effectiveUiStyle === "ios"
                            nowPlaying: playerBackend
                            // The mini player's backdrop takes the beat over, at full strength.
                            drivesLoudness: !mainWindow.miniPlayer
                            lyricsVisible: mainWindow.lyricsVisible
                            theme: appTheme
                            animatedFrame: animatedArtProvider ? animatedArtProvider.frameUrl : ""
                            idleArtwork: mainWindow.helloMounted ? "qrc:/shared/icon.png" : ""
                        }
                    }

                    // Passive activity watchers to wake iOS/tvOS auto-hidden controls on real pointer/touch/wheel activity
                    HoverHandler {
                        property bool hasLast: false
                        property real lastX: -1
                        property real lastY: -1
                        onHoveredChanged: if (!hovered) hasLast = false
                        onPointChanged: {
                            if (!hovered) return
                            const px = point.position.x
                            const py = point.position.y
                            if (!hasLast) {
                                lastX = px
                                lastY = py
                                hasLast = true
                                return
                            }
                            if (Math.hypot(px - lastX, py - lastY) > 2) {
                                lastX = px
                                lastY = py
                                // On the iPhone styles only a pointer on its way to a control counts.
                                if (!mainWindow.phoneLyrics || py > playerColumn.remoteProgressBar.y - 60)
                                    mainWindow.noteActivity()
                                else
                                    ambientTimer.rearm()
                            }
                        }
                    }
                    // On top of everything, or a press on a button or slider goes unseen and the
                    // controls leave from under the finger.
                    Item {
                        anchors.fill: parent
                        z: 1000
                        PointHandler {
                            id: pressWatcher
                            target: null
                            grabPermissions: PointerHandler.TakeOverForbidden
                            onActiveChanged: if (active || mainWindow.phoneLyrics) mainWindow.noteActivity()
                        }
                    }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function (event) {
                            event.accepted = false
                            mainWindow.noteActivity()
                        }
                    }

                    component RemoteRing: SmoothRect {
                        property bool active: false
                        anchors.fill: parent
                        anchors.margins: -4
                        color: "transparent"
                        border.color: "#f5f6ff"
                        border.width: 2
                        radius: Math.min(height * 0.42, 11)
                        antialiasing: true
                        opacity: active ? 1.0 : 0.0
                        visible: opacity > 0.001
                        Behavior on opacity {
                            NumberAnimation {
                                duration: 220
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                            }
                        }
                    }

                    RemoteRing {
                        parent: playerColumn.remoteProgressBar
                        anchors.topMargin: 4
                        anchors.bottomMargin: 4
                        active: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "progress"
                            && mainWindow.effectiveUiStyle !== "tvos"
                    }

                    PlayerColumn {
                        id: playerColumn
                        explicit: mainWindow.explicitSong
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        objectName: "playerColumn"
                        anchors.fill: parent
                        nowPlaying: playerBackend
                        theme: appTheme
                        backdropSource: scenery
                        appWindow: mainWindow
                        immersiveHost: mainWindow.helloRevealProgress < 1 ? null : scenery
                        uiStyle: mainWindow.effectiveUiStyle
                        lyricsVisible: mainWindow.lyricsVisible
                        iosControlsIdle: mainWindow.iosControlsIdle
                        phoneIdle: mainWindow.landscapeIdle
                        tvosControlsIdle: mainWindow.tvosControlsIdle
                        immersiveIdle: mainWindow.immersiveIdle
                        oldMacIdle: mainWindow.oldMacIdle
                        lyricsAvailable: mainWindow.lyricsAvailable
                        menuExtras: mainWindow.favoriteMenuItems.concat([
                            { label: "Looks", symbol: "qrc:/icons/sym-looks.png", stay: true, onSelect: function () { appMenuView.replaceItems(mainWindow.lookItems(), {}) } }
                        ], mainWindow.oldMacMenuItems)
                        menuFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "menu"
                        progressFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "progress"
                            && mainWindow.effectiveUiStyle === "tvos"
                        menuView: appMenuView
                        onOpenSettings: settingsSheet.present()
                        onOpenLyrics: lyricsSheet.present()
                        onOpenSources: mainWindow.showSourcesInMenu()
                        onOpenAmbient: mainWindow.openAmbient()
                        onOpenFavorites: favoritesSheet.present()
                        onToggleLyrics: {
                            mainWindow.toggleLyrics()
                            mainWindow.wakeIosControls()
                        }
                        z: 4
                    }

                    LyricsColumn {
                        id: lyricsColumn
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        objectName: "lyricsColumn"
                        readonly property real iosCluster: Math.min(mainWindow.uiWidth, 460)
                        readonly property real iosInset: mainWindow.uiWidth * 0.082
                        readonly property real iosHeaderBottom: mainWindow.uiHeight * 0.15 + iosCluster * 0.0915
                        uiStyle: mainWindow.effectiveUiStyle
                        controlsIdle: mainWindow.controlsIdle
                        // The lower fade moves with the controls.
                        idleProgress: uiStyle === "ios" || uiStyle === "phone_landscape" ? 1 - playerColumn.iosSettled : -1
                        phoneUnit: playerColumn.phoneUnit
                        phoneAnchor: playerColumn.phoneLyricsAnchor
                        x: {
                            if (uiStyle === "ios") return Math.round(iosInset)
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneRightX)
                            if (uiStyle === "ipados") return Math.round(mainWindow.uiWidth * 0.485)
                            if (uiStyle === "tvos") return Math.round(mainWindow.uiWidth * 0.4375)
                            if (uiStyle === "macos_old") return Math.round(mainWindow.uiWidth * 0.5 + 20)
                            return Math.round(mainWindow.uiWidth * 0.5 + appTheme.lyricsLeftInset)
                        }
                        y: {
                            if (uiStyle === "ios") return Math.round(iosHeaderBottom)
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneLyricsTop)
                            if (uiStyle === "ipados" || uiStyle === "tvos") return 0
                            if (uiStyle === "macos_old") return 54
                            return appTheme.titlebarHeight
                        }
                        width: {
                            if (uiStyle === "ios") return Math.round(mainWindow.uiWidth * 0.836)
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneRightW)
                            if (uiStyle === "ipados") return Math.round(mainWindow.uiWidth * 0.44 - 16)
                            if (uiStyle === "tvos") return Math.round(mainWindow.uiWidth * 0.49)
                            if (uiStyle === "macos_old") return Math.round(mainWindow.uiWidth * 0.5 - 20)
                            return Math.round(mainWindow.uiWidth * appTheme.lyricsWidthRatio)
                        }
                        height: {
                            if (uiStyle === "ios") return Math.max(140, Math.round(mainWindow.uiHeight - iosHeaderBottom))
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneLyricsHeight)
                            if (uiStyle === "ipados" || uiStyle === "tvos") return mainWindow.uiHeight
                            return mainWindow.uiHeight - y
                        }
                        nowPlaying: playerBackend
                        theme: appTheme
                        inputBottom: uiStyle === "ios" && !controlsIdle
                            ? playerColumn.remoteProgressBar.y - 12 - y
                            : uiStyle === "phone_landscape" && !controlsIdle
                            ? playerColumn.phoneFooterTop - y : height
                        windowWidth: mainWindow.uiWidth
                        windowHeight: mainWindow.uiHeight
                        controlsTop: uiStyle === "ios" ? playerColumn.remoteProgressBar.y - 12 - y
                            : uiStyle === "phone_landscape" ? playerColumn.phoneFooterTop - y : height
                        sideRoom: uiStyle === "ios" ? x : 24
                        onScrolled: function (forward) { mainWindow.lyricsScrolled(forward) }
                        onControlsRequested: mainWindow.wakeIosControls()
                        showPronunciation: mainWindow.showPronunciation
                        showTranslation: mainWindow.showTranslation
                        onShareLyricRequested: function (lineIndex, sourceGeom) {
                            if (mainWindow.anySheetOpen)
                                return
                            // Window coordinates -> the scaled UI root the sheet lives in.
                            const geom = {}
                            for (const key in sourceGeom)
                                geom[key] = sourceGeom[key] / mainWindow.uiScale
                            shareLyricsSheet.openForLine(lineIndex, geom)
                        }
                        transformOrigin: Item.Center
                        opacity: 1
                        scale: 1
                        Component.onCompleted: if (!mainWindow.lyricsVisible) {
                            opacity = 0
                            scale = 0.95
                        }
                        // Portrait iOS: they come up from below by the height between the header
                        // and the controls, on the cover's spring, and go back down the same way.
                        readonly property real iosAway: uiStyle === "ios" ? 1 - playerColumn.iosCompactProgress : 0
                        property real iosAwayScale: 0.95
                        transform: [
                            Scale {
                                origin.x: lyricsColumn.width / 2
                                origin.y: lyricsColumn.height / 2
                                xScale: 1 - (1 - lyricsColumn.iosAwayScale) * lyricsColumn.iosAway
                                yScale: xScale
                            },
                            Translate {
                                y: lyricsColumn.iosAway * Math.max(0, playerColumn.remoteProgressBar.y - 12 - lyricsColumn.y)
                            }
                        ]
                        visible: opacity > 0.001
                        enabled: mainWindow.lyricsVisible
                        // Immersive artwork glows far past the cover, so the lyrics go above it.
                        z: playerColumn.bleedProgress > 0.001 ? 5 : 3

                        Connections {
                            target: mainWindow
                            function onLyricsVisibleChanged() {
                                console.log("[anim] lyricsVisible -> " + mainWindow.lyricsVisible)
                                lyricsShowAnim.stop()
                                lyricsHideAnim.stop()
                                iosLyricsFade.stop()
                                lyricsColumn.endBrowse()
                                if (lyricsColumn.uiStyle === "ios") {
                                    const away = lyricsColumn.iosAway
                                    if (away < 0.001 || away > 0.999)
                                        lyricsColumn.iosAwayScale = mainWindow.lyricsVisible ? 0.95 : 0.9
                                    lyricsColumn.scale = 1
                                    iosLyricsFade.start()
                                } else if (mainWindow.lyricsVisible)
                                    lyricsShowAnim.start()
                                else
                                    lyricsHideAnim.start()
                            }
                        }

                        SequentialAnimation {
                            id: iosLyricsFade
                            PauseAnimation { duration: mainWindow.lyricsVisible ? 100 : 0 }
                            NumberAnimation {
                                target: lyricsColumn
                                property: "opacity"
                                to: mainWindow.lyricsVisible ? 1 : 0
                                duration: mainWindow.lyricsVisible ? 300 : 180
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.42, 0, 0.58, 1, 1, 1]
                            }
                        }

                        // Show: 100ms delay so the player column leads, then 500ms cubic-bezier(0.22, 1, 0.36, 1).
                        SequentialAnimation {
                            id: lyricsShowAnim
                            PauseAnimation { duration: mainWindow.effectiveUiStyle === "phone_landscape" ? 0 : appTheme.toggleDelay }
                            ParallelAnimation {
                                NumberAnimation {
                                    target: lyricsColumn
                                    property: "opacity"
                                    to: 1
                                    duration: appTheme.toggleDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                                }
                                NumberAnimation {
                                    target: lyricsColumn
                                    property: "scale"
                                    to: 1
                                    duration: appTheme.toggleDuration
                                    easing.type: Easing.BezierSpline
                                    easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                                }
                            }
                        }

                        // Hide: 0ms delay, 200ms cubic-bezier(0.22, 1, 0.36, 1) to scale 0.95 & opacity 0.
                        ParallelAnimation {
                            id: lyricsHideAnim
                            NumberAnimation {
                                target: lyricsColumn
                                property: "opacity"
                                to: 0
                                duration: appTheme.toggleDisableDuration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                            }
                            NumberAnimation {
                                target: lyricsColumn
                                property: "scale"
                                to: 0.95
                                duration: appTheme.toggleDisableDuration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                            }
                        }
                    }

                    LyricsPill {
                        id: lyricsPill
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        opacity: mainWindow.tvosControlsIdle || mainWindow.immersiveIdle ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: mainWindow.immersiveIdle ? 700 : 300; easing.type: Easing.InOutQuad } }
                        visible: mainWindow.effectiveUiStyle !== "ios" && mainWindow.effectiveUiStyle !== "phone_landscape" && !mainWindow.oldMacStyle && opacity > 0.001
                        enabled: !mainWindow.tvosControlsIdle && !mainWindow.immersiveIdle
                        uiStyle: mainWindow.effectiveUiStyle
                        x: {
                            if (uiStyle === "tvos") return Math.round(parent.width * 0.958 - width)
                            return parent.width - width - 8
                        }
                        y: {
                            if (uiStyle === "tvos") return Math.round(parent.height * 0.9695 - height)
                            return parent.height - height - 8
                        }
                        backdropSource: scenery
                        liquidGlass: mainWindow.liquidGlass
                        windowHeight: mainWindow.uiHeight
                        tvButtonSize: playerColumn.remoteMenuButton.height
                        lyricsVisible: mainWindow.lyricsVisible
                        lyricsAvailable: mainWindow.lyricsAvailable
                        translationAvailable: mainWindow.hasTtmlAnnotations
                        translationEnabled: mainWindow.showPronunciation || mainWindow.showTranslation
                        lyricsFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "lyrics"
                        translationFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "translation"
                        theme: appTheme
                        onToggleLyrics: mainWindow.toggleLyrics()
                        onOpenTranslateMenu: function (anchor) { mainWindow.openTranslateMenu(anchor, "top-end") }
                        z: 16
                    }

                    TvInfoButton {
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        opacity: mainWindow.tvosControlsIdle || mainWindow.immersiveIdle ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
                        visible: mainWindow.effectiveUiStyle === "tvos" && opacity > 0.001
                        enabled: !mainWindow.tvosControlsIdle && !mainWindow.immersiveIdle
                        height: playerColumn.tvControlSize
                        x: Math.round(parent.width * 0.042)
                        y: lyricsPill.y
                        backdropSource: scenery
                        liquidGlass: mainWindow.liquidGlass
                        focused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "info"
                        theme: appTheme
                        onClicked: lyricsSheet.present()
                        z: 16
                    }

                    // iPad: under the volume bar. It stays there when the player moves to the middle.
                    AirplayButton {
                        id: ipadAirplay
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        opacity: mainWindow.airplayIdle ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: mainWindow.airplayIdle ? 700 : 300; easing.type: Easing.InOutQuad } }
                        visible: appSettings.airplayShown && mainWindow.effectiveUiStyle === "ipados" && sourcesSupported && !mainWindow.helloActive && opacity > 0.001
                        enabled: !mainWindow.airplayIdle
                        x: Math.round(playerColumn.ipadAirplayX - width / 2)
                        y: Math.round(playerColumn.ipadAirplayY - height / 2)
                        iconSize: playerColumn.ipadAirplaySize
                        sourcesSupported: Boolean(playerBackend.sourcesSupported)
                        onSourcesHovered: mainWindow.prepareSources()
                        onOpenSources: mainWindow.openSourcePicker(ipadAirplay, "top-start")
                        z: 16
                    }

                    SingControl {
                        id: singControl
                        readonly property string uiStyle: mainWindow.effectiveUiStyle
                        readonly property bool shown: singMode.available && appSettings.singButton
                            && !mainWindow.tvosControlsIdle
                            && !mainWindow.helloActive
                            && !mainWindow.immersiveIdle && !mainWindow.oldMacStyle
                            && (mainWindow.lyricsVisible || singMode.enabled)
                        readonly property bool phone: uiStyle === "ios" || uiStyle === "phone_landscape"
                        property real fade: shown && !mainWindow.ambientOpen ? 1.0 : 0.0
                        Behavior on fade { NumberAnimation { duration: 300; easing.type: Easing.InOutQuad } }
                        opacity: fade * (phone ? Math.max(0, Math.min(1, playerColumn.iosFloating)) : 1.0)
                        visible: opacity > 0.001
                        enabled: shown && !mainWindow.iosControlsIdle && !mainWindow.landscapeIdle
                        backdropSource: scenery
                        liquidGlass: mainWindow.liquidGlass
                        active: singMode.enabled
                        level: singMode.level
                        vocalsOnly: singMode.vocalsOnly
                        ready: singModel.ready
                        download: singModel.downloading ? singModel.progress : -1
                        focused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "sing"
                        adjusting: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "singLevel"
                        // Turned off or hidden some other way: the remote moves on.
                        onActiveChanged: if (!active && mainWindow.remotePlayerTarget === "singLevel")
                            mainWindow.remotePlayerTarget = "sing"
                        // On tvOS it sits beside the menu button, above the progress bar.
                        readonly property Item tvMenu: playerColumn.remoteMenuButton
                        buttonSize: uiStyle === "ios" || uiStyle === "phone_landscape" ? 38 : lyricsPill.pillSize
                        anchorRight: uiStyle === "ios" ? playerColumn.iosInset + playerColumn.iosContentW
                            : uiStyle === "phone_landscape"
                                // Over the end of the lyrics, or beside the column, clear of the volume.
                                ? mainWindow.lyricsVisible ? playerColumn.phoneRightX + playerColumn.phoneRightW : Math.min(mainWindow.uiWidth - 10, playerColumn.phoneRightX + playerColumn.phoneRightW + 54)
                            : uiStyle === "tvos" ? tvMenu.x - playerColumn.tvControlGap
                            : lyricsPill.x + lyricsPill.width
                        anchorBottom: uiStyle === "ios" ? playerColumn.remoteProgressBar.y - 24
                            : uiStyle === "phone_landscape" ? playerColumn.phoneFloatY + buttonSize / 2
                            : uiStyle === "tvos" ? tvMenu.y + tvMenu.height
                            : lyricsPill.y - 8
                        onToggled: function (on) {
                            if (on && !singModel.ready) askForModel()
                            else singMode.enabled = on
                        }
                        // Sing mode turns on by itself after a download that started here.
                        property bool waiting: false
                        function askForModel() {
                            if (singModel.downloading) {
                                appAlertView.confirm("Stop the download?", "Sing mode needs the voice model to work.",
                                                     { confirmText: "Stop", cancelText: "Keep Going", destructive: true,
                                                       onConfirm: function () { singModel.cancel() } })
                                return
                            }
                            appAlertView.confirm("Download Sing mode?",
                                                 "Sing mode turns the singer or the music down with a voice model that runs on this computer. It's a "
                                                 + singModel.sizeText + " download, and you can remove it in Settings.",
                                                 { confirmText: "Download", cancelText: "Not Now",
                                                   onConfirm: function () { startDownload(true) } })
                        }
                        function startDownload(thenSing) {
                            singModel.download()
                            waiting = thenSing
                        }
                        onLevelEdited: function (level) { singMode.level = level }
                        onLevelReset: singMode.resetLevel()
                        z: 17
                    }

                    Connections {
                        target: appSettings
                        function onSingButtonChanged() {
                            if (appSettings.singButton) return
                            singMode.enabled = false
                            singControl.waiting = false
                        }
                    }

                    Connections {
                        target: singModel
                        function onFinished() {
                            if (singControl.waiting) singMode.enabled = true
                            singControl.waiting = false
                        }
                        function onFailed(message) {
                            const thenSing = singControl.waiting
                            appAlertView.confirm("Couldn't download Sing mode", message,
                                                 { confirmText: "Try Again", cancelText: "Close",
                                                   onConfirm: function () { singControl.startDownload(thenSing) } })
                        }
                    }

                    Connections {
                        target: songFiles
                        function onFailed(message) {
                            appAlertView.open({ title: "Couldn't use that file", message: message,
                                                actions: [{ text: "OK", style: "cancel" }] })
                        }
                    }

                    Connections {
                        target: singMode
                        function onEnabledChanged() {
                            if (!singMode.enabled || !singControl.visible) {
                                waveGlow.stop()
                                return
                            }
                            const half = singControl.buttonSize / 2
                            const start = singControl.parent.mapToItem(waveGlow, singControl.anchorRight - half,
                                                                       singControl.anchorBottom - half)
                            waveGlow.play(start.x, start.y)
                        }
                        function onFailed() {
                            appAlertView.confirm("Sing mode stopped", "It couldn't keep up with the song or couldn't process this player's sound. The song plays normally again.",
                                                 { confirmText: "OK", cancelText: "Close" })
                        }
                        function onUnheard() {
                            appAlertView.confirm(
                                "Sing mode can't hear your music",
                                "Allow yourLyrics in System Settings → Privacy & Security → Screen & System Audio Recording. If it isn't listed, open yourLyrics from Finder instead of a terminal.",
                                {
                                    confirmText: "Open Settings",
                                    cancelText: "Turn Off",
                                    onConfirm: function () {
                                        Qt.openUrlExternally("x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
                                    },
                                    onCancel: function () { singMode.enabled = false }
                                })
                        }
                    }

                    IosBottomBar {
                        id: iosBottomBar
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        visible: mainWindow.effectiveUiStyle === "ios" || mainWindow.effectiveUiStyle === "phone_landscape"
                        anchors.fill: parent
                        theme: appTheme
                        lyricsVisible: mainWindow.lyricsVisible
                        lyricsAvailable: mainWindow.lyricsAvailable
                        translationAvailable: mainWindow.hasTtmlAnnotations
                        translationEnabled: mainWindow.showPronunciation || mainWindow.showTranslation
                        controlsIdle: mainWindow.iosControlsIdle
                        shown: playerColumn.phoneControlsAlpha
                        drop: phoneLandscape ? playerColumn.phoneFooterDrop : playerColumn.iosFooterDrop
                        floating: Math.max(0, Math.min(1, playerColumn.iosFloating))
                        phoneLandscape: mainWindow.effectiveUiStyle === "phone_landscape"
                        barX: playerColumn.phoneRightX
                        barWidth: playerColumn.phoneRightW
                        barCenterY: playerColumn.phoneActionsY
                        phoneUnit: playerColumn.phoneUnit
                        progressTop: playerColumn.remoteProgressBar.y
                        windowWidth: mainWindow.uiWidth
                        windowHeight: mainWindow.uiHeight
                        onToggleLyrics: mainWindow.toggleLyrics()
                        onOpenTranslateMenu: function (anchor) { mainWindow.openTranslateMenu(anchor, "top-start") }
                        sourcesSupported: Boolean(playerBackend.sourcesSupported)
                        onSourcesHovered: mainWindow.prepareSources()
                        onOpenSources: function (anchor) { mainWindow.openSourcePicker(anchor, "top-center") }
                        z: 16
                    }

                    VolumePill {
                        id: volumePill
                        opacity: mainWindow.airplayIdle ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: mainWindow.airplayIdle ? 700 : 300; easing.type: Easing.InOutQuad } }
                        visible: (appSettings.airplayShown || appSettings.volumeShown)
                            && mainWindow.effectiveUiStyle === "macos" && !mainWindow.helloActive && opacity > 0.001
                        enabled: !mainWindow.airplayIdle
                        layer.enabled: mainWindow.playerReveal < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.playerReveal }
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 8
                        anchors.rightMargin: 8
                        backdropSource: scenery
                        liquidGlass: mainWindow.liquidGlass
                        value: playerBackend.volume
                        theme: appTheme
                        onVolumeChanged: function (fraction) { playerBackend.setVolume(fraction) }
                        onAirPlayHovered: mainWindow.prepareSources()
                        onAirPlayRequested: function (anchor) { mainWindow.openSourcePicker(anchor, "bottom-center") }
                        z: 60
                    }

                    Loader {
                        id: helloLoader
                        anchors.fill: parent
                        active: mainWindow.helloMounted
                        // Above the window chrome and volume pill: only the backdrop shows.
                        z: 66
                        sourceComponent: HelloScreen {
                            backdropSource: backdrop
                            theme: appTheme
                            appWindow: mainWindow.isAndroid ? null : mainWindow
                            fontResolver: mainWindow.resolvedFontFamily
                            player: playerBackend
                            initialUiStyle: mainWindow.helloInitialUiStyle
                            initialTheme: mainWindow.uiTheme
                            initialLiquidGlass: mainWindow.liquidGlass
                            onSetupFinished: function (settings) { mainWindow.applyHelloSettings(settings) }
                            onDismissStarted: mainWindow.beginHelloReveal()
                            onFinished: mainWindow.helloMounted = false
                        }
                        onLoaded: item.forceActiveFocus()
                    }

                    WindowChrome {
                        visible: !mainWindow.isAndroid
                        opacity: mainWindow.ambientOpen || mainWindow.immersiveIdle ? 0.0 : 1.0
                        Behavior on opacity { NumberAnimation { duration: mainWindow.immersiveIdle ? 700 : 300; easing.type: Easing.InOutQuad } }
                        anchors.fill: parent
                        window: mainWindow
                        appWindow: mainWindow
                        theme: appTheme
                        z: 50
                    }

                    // When iOS/tvOS controls are auto-hidden, hide the cursor and block
                    // hover/clicks on underlying controls & lyrics until real user activity.
                    MouseArea {
                        id: idleShield
                        anchors.fill: parent
                        // With the player still on screen, the cursor and its clicks stay.
                        visible: mainWindow.controlsIdle && !mainWindow.oldMacStyle && !mainWindow.phoneLyrics && (!mainWindow.airplayIdle || mainWindow.immersiveIdle)
                        enabled: visible
                        hoverEnabled: true
                        acceptedButtons: Qt.AllButtons
                        cursorShape: Qt.BlankCursor
                        property bool hasAnchor: false
                        property real anchorX: 0
                        property real anchorY: 0
                        onVisibleChanged: hasAnchor = false
                        onPositionChanged: function (mouse) {
                            if (!hasAnchor) {
                                anchorX = mouse.x
                                anchorY = mouse.y
                                hasAnchor = true
                                return
                            }
                            if (Math.hypot(mouse.x - anchorX, mouse.y - anchorY) > 3)
                                mainWindow.wakeIosControls()
                        }
                        onPressed: mainWindow.wakeIosControls()
                        onWheel: mainWindow.wakeIosControls()
                        z: 65
                    }

                    // Dims the scaled-back page under a presented SheetView (matching .sheetview__dim)
                    Rectangle {
                        anchors.fill: parent
                        color: "#000000"
                        opacity: 0.3 * mainWindow.sheetProgress
                        visible: opacity > 0.001
                        z: 70
                    }
                }

                SettingsSheet {
                    id: settingsSheet
                    objectName: "settingsSheet"
                    theme: appTheme
                    appWindow: mainWindow
                    menuView: appMenuView
                    alertView: appAlertView
                    // The song's own backdrop, without the immersive photo.
                    backdropSource: backdrop
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    onOpenRecapRequested: recapSheet.present()
                    onOpenFavoritesRequested: favoritesSheet.present()
                    z: 80
                }

                FavoritesSheet {
                    id: favoritesSheet
                    objectName: "favoritesSheet"
                    theme: appTheme
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    z: 82
                }

                RecapSheet {
                    id: recapSheet
                    objectName: "recapSheet"
                    theme: appTheme
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    z: 82
                }

                LyricsSheet {
                    id: lyricsSheet
                    objectName: "lyricsSheet"
                    theme: appTheme
                    appWindow: mainWindow
                    menuView: appMenuView
                    nowPlaying: playerBackend
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    z: 80
                }

                UpdateSheet {
                    id: updateSheet
                    objectName: "updateSheet"
                    theme: appTheme
                    appWindow: mainWindow
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    z: 82
                }

                ShareLyricsSheet {
                    id: shareLyricsSheet
                    objectName: "shareLyricsSheet"
                    theme: appTheme
                    nowPlaying: playerBackend
                    // The song's own backdrop, without the immersive photo.
                    backdropSource: backdrop
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    z: 82
                }
            }

            // Bursts out of the Sing button when Sing mode comes on.
            WaveGlow {
                id: waveGlow
                anchors.fill: parent
                scene: menuBackdropRoot
                cornerRadius: mainWindow.displayCornerRadius / mainWindow.uiScale
                pixelScale: mainWindow.uiScale
                loudness: loudnessTap.active ? (loudnessTap.spectrumScale - 1) * 3 : 0
                z: 90
            }

            AmbientView {
                id: ambientView
                objectName: "ambientView"
                anchors.fill: parent
                nowPlaying: playerBackend
                theme: appTheme
                open: mainWindow.ambientOpen
                showPronunciation: mainWindow.showPronunciation
                showTranslation: mainWindow.showTranslation
                coverRect: playerColumn.coverRect
                coverCornered: playerColumn.coverCornered
                onCloseRequested: mainWindow.closeAmbient()
                z: 92
            }

            MenuView {
                id: appMenuView
                objectName: "appMenuView"
                theme: appTheme
                backdropSource: menuBackdropRoot
                menuTheme: mainWindow.uiTheme
                liquidGlass: mainWindow.liquidGlass
                z: 95
            }

            AlertView {
                id: appAlertView
                objectName: "appAlertView"
                theme: appTheme
                backdropSource: menuBackdropRoot
                alertTheme: mainWindow.uiTheme
                remoteFocusVisible: mainWindow.remoteNavigation && mainWindow.remoteFocusVisible
                liquidGlass: mainWindow.liquidGlass
                z: 98
            }
        }

        DebugStats {
            visible: appSettings.developerMode && appSettings.showStats
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 12
            z: 99
        }

        ResizeHandles {
            visible: !mainWindow.isAndroid && !mainWindow.maximized && !mainWindow.fullscreen
            anchors.fill: parent
            window: mainWindow
            z: 100
        }
    }
}
