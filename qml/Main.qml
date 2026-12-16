import QtCore
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "chrome"
import "lyrics"
import "player"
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

    property bool lyricsVisible: session.lyricsVisible
    onLyricsVisibleChanged: session.lyricsVisible = lyricsVisible

    // Where you left off: window frame, lyrics view and mini player.
    Settings {
        id: session
        category: "session"
        property int x: 0
        property int y: 0
        property int width: 0
        property int height: 0
        property bool maximized: false
        property bool lyricsVisible: true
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
    property string uiStyle: appSettings.uiStyle // "auto" | "macos" | "ios" | "ipados" | "tvos"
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
        const styles = ["macos", "tvos", "ios", "ipados"]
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
        const lyricsAvailable = tvStyle || effectiveUiStyle === "macos" || effectiveUiStyle === "ipados"
        if (tvStyle && key === Qt.Key_Up && remotePlayerTarget === "progress") {
            remotePlayerTarget = "menu"
        } else if (tvStyle && key === Qt.Key_Down && remotePlayerTarget === "menu") {
            remotePlayerTarget = "progress"
        } else if (key === Qt.Key_Up) {
            if (tvStyle && remotePlayerTarget === "menu")
                return
            if (remotePlayerTarget !== "progress")
                remoteBottomTarget = remotePlayerTarget
            remotePlayerTarget = "progress"
        } else if (key === Qt.Key_Down && remotePlayerTarget === "progress") {
            remotePlayerTarget = tvStyle
                ? (remoteBottomTarget === "translation" && hasTtmlAnnotations ? "translation" : "lyrics")
                : (lyricsAvailable ? remoteBottomTarget : "menu")
        } else if (key === Qt.Key_Left || key === Qt.Key_Right) {
            if (remotePlayerTarget === "progress") {
                if (playerBackend.controlsAvailable && playerBackend.duration > 0) {
                    const delta = key === Qt.Key_Left ? -10 : 10
                    playerBackend.seek(Math.max(0, Math.min(playerBackend.duration, playerBackend.position + delta)))
                }
            } else if (tvStyle) {
                if (remotePlayerTarget !== "menu")
                    remotePlayerTarget = key === Qt.Key_Right && hasTtmlAnnotations ? "translation" : "lyrics"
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
                lyricsVisible = !lyricsVisible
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
        shareLyricsSheet.progress
    )
    readonly property bool anySheetOpen: settingsSheet.sheetState !== "closed"
        || lyricsSheet.sheetState !== "closed"
        || updateSheet.sheetState !== "closed"
        || shareLyricsSheet.sheetState !== "closed"
    property bool controlsIdle: false
    readonly property bool iosControlsIdle: controlsIdle && effectiveUiStyle === "ios"
    readonly property bool tvosControlsIdle: controlsIdle && effectiveUiStyle === "tvos"
    readonly property bool controlsIdleEligible: ((effectiveUiStyle === "ios" && lyricsVisible)
        || effectiveUiStyle === "tvos")
        && !anySheetOpen
        && !playerColumn.menuOpen
        && !appAlertView.isOpen

    function wakeIosControls() {
        if (controlsIdle)
            controlsIdle = false
        if (controlsIdleEligible)
            controlsIdleTimer.restart()
        else
            controlsIdleTimer.stop()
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
        interval: 2500
        running: mainWindow.controlsIdleEligible && !mainWindow.controlsIdle && !mainWindow.helloActive
        onTriggered: {
            if (mainWindow.controlsIdleEligible)
                mainWindow.controlsIdle = true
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
                    settingsSheet.dismiss(0)
                updateSheet.present()
            } else if (updateChecker.version !== updateChecker.skippedVersion && !mainWindow.anySheetOpen) {
                updateSheet.present()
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

    // Mini player (desktop): swaps the main window for a small always-on-top one.
    property bool miniPlayer: false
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
            nowPlaying: playerBackend
            theme: appTheme
            visible: true
            showPronunciation: mainWindow.showPronunciation
            showTranslation: mainWindow.showTranslation
            explicit: mainWindow.explicitSong
            onExpandRequested: Qt.callLater(mainWindow.setMiniPlayer, false)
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

    Rectangle {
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
        radius: mainWindow.windowCornerRadius
        color: "#000000"
        antialiasing: true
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

            // Inactive TV remote shortcuts:
            // - Left / Right skip previous / next track WITHOUT waking controls from inactive.
            // - Center button toggles play/pause, wakes controls, and focuses the playback slider.
            if (mainWindow.remoteNavigation && onPlayer && wasIdle) {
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

            mainWindow.wakeIosControls()
            if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                event.accepted = true
                return
            }
            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) {
                if (event.key === Qt.Key_Back && mainWindow.backHandled) {
                    event.accepted = true
                    return
                }
                if (mainWindow.dismissTopOverlay()) {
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

            Rectangle {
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
                    enabled: !mainWindow.anySheetOpen
                    layer.enabled: mainWindow.sheetProgress > 0.001 || mainWindow.tvSettingsOpen
                    layer.smooth: true
                    layer.effect: MultiEffect {
                        maskEnabled: !mainWindow.tvSettingsOpen
                        blurEnabled: mainWindow.tvSettingsOpen
                        blurMax: 64
                        blurMultiplier: 1.8
                        blur: Math.max(settingsSheet.fullScreenOpacity, lyricsSheet.fullScreenOpacity, updateSheet.fullScreenOpacity)
                        autoPaddingEnabled: false
                        maskSource: pageMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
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

                    Backdrop {
                        id: backdrop
                        objectName: "backdrop"
                        anchors.fill: parent
                        uiStyle: mainWindow.effectiveUiStyle
                        forcePortrait: mainWindow.effectiveUiStyle === "ios"
                        nowPlaying: playerBackend
                        lyricsVisible: mainWindow.lyricsVisible
                        theme: appTheme
                        animatedFrame: animatedArtProvider ? animatedArtProvider.frameUrl : ""
                        idleArtwork: mainWindow.helloMounted ? "qrc:/shared/icon.png" : ""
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
                                mainWindow.wakeIosControls()
                            }
                        }
                    }
                    PointHandler {
                        target: null
                        grabPermissions: PointerHandler.TakeOverForbidden
                        onActiveChanged: if (active) mainWindow.wakeIosControls()
                    }
                    WheelHandler {
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onWheel: function (event) {
                            event.accepted = false
                            mainWindow.wakeIosControls()
                        }
                    }

                    component RemoteRing: Rectangle {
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
                    }

                    PlayerColumn {
                        id: playerColumn
                        explicit: mainWindow.explicitSong
                        layer.enabled: mainWindow.helloRevealProgress < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.helloRevealProgress }
                        objectName: "playerColumn"
                        anchors.fill: parent
                        nowPlaying: playerBackend
                        theme: appTheme
                        backdropSource: backdrop
                        appWindow: mainWindow
                        uiStyle: mainWindow.effectiveUiStyle
                        lyricsVisible: mainWindow.lyricsVisible
                        iosControlsIdle: mainWindow.iosControlsIdle
                        tvosControlsIdle: mainWindow.tvosControlsIdle
                        menuFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "menu"
                        menuView: appMenuView
                        onOpenSettings: settingsSheet.present()
                        onOpenLyrics: lyricsSheet.present()
                        onToggleLyrics: {
                            mainWindow.lyricsVisible = !mainWindow.lyricsVisible
                            mainWindow.wakeIosControls()
                        }
                        z: 4
                    }

                    LyricsColumn {
                        id: lyricsColumn
                        layer.enabled: mainWindow.helloRevealProgress < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.helloRevealProgress }
                        objectName: "lyricsColumn"
                        readonly property real iosCluster: Math.min(mainWindow.uiWidth, 460)
                        readonly property real iosInset: mainWindow.uiWidth * 0.085
                        readonly property real iosHeaderBottom: mainWindow.uiHeight * 0.08 + iosCluster * 0.174 + 16
                        uiStyle: mainWindow.effectiveUiStyle
                        controlsIdle: mainWindow.controlsIdle
                        x: {
                            if (uiStyle === "ios") return Math.round(iosInset)
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneRightX)
                            if (uiStyle === "ipados") return Math.round(mainWindow.uiWidth * 0.485)
                            if (uiStyle === "tvos") return Math.round(mainWindow.uiWidth * 0.4375)
                            return Math.round(mainWindow.uiWidth * 0.5 + appTheme.lyricsLeftInset)
                        }
                        y: {
                            if (uiStyle === "ios") return Math.round(iosHeaderBottom)
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneLyricsTop)
                            if (uiStyle === "ipados" || uiStyle === "tvos") return 0
                            return appTheme.titlebarHeight
                        }
                        width: {
                            if (uiStyle === "ios") return Math.round(mainWindow.uiWidth * 0.83)
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneRightW)
                            if (uiStyle === "ipados") return Math.round(mainWindow.uiWidth * 0.44 - 16)
                            if (uiStyle === "tvos") return Math.round(mainWindow.uiWidth * 0.49)
                            return Math.round(mainWindow.uiWidth * appTheme.lyricsWidthRatio)
                        }
                        height: {
                            if (uiStyle === "ios") return Math.max(140, Math.round(mainWindow.uiHeight - iosHeaderBottom))
                            if (uiStyle === "phone_landscape") return Math.round(playerColumn.phoneLyricsHeight)
                            if (uiStyle === "ipados" || uiStyle === "tvos") return mainWindow.uiHeight
                            return mainWindow.uiHeight - appTheme.titlebarHeight
                        }
                        nowPlaying: playerBackend
                        theme: appTheme
                        windowWidth: mainWindow.uiWidth
                        windowHeight: mainWindow.uiHeight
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
                        visible: opacity > 0.001
                        enabled: mainWindow.lyricsVisible
                        z: 3

                        Connections {
                            target: mainWindow
                            function onLyricsVisibleChanged() {
                                console.log("[anim] lyricsVisible -> " + mainWindow.lyricsVisible)
                                lyricsShowAnim.stop()
                                lyricsHideAnim.stop()
                                if (mainWindow.lyricsVisible)
                                    lyricsShowAnim.start()
                                else
                                    lyricsHideAnim.start()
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
                                // Portrait iOS: lyrics vanish almost at once as the artwork expands
                                duration: mainWindow.effectiveUiStyle === "ios" ? 60 : appTheme.toggleDisableDuration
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
                        layer.enabled: mainWindow.helloRevealProgress < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.helloRevealProgress }
                        opacity: mainWindow.tvosControlsIdle ? 0.0 : 1.0
                        Behavior on opacity {
                            enabled: mainWindow.effectiveUiStyle === "tvos"
                            NumberAnimation { duration: 300; easing.type: Easing.InOutQuad }
                        }
                        visible: mainWindow.effectiveUiStyle !== "ios" && mainWindow.effectiveUiStyle !== "phone_landscape" && opacity > 0.001
                        enabled: !mainWindow.tvosControlsIdle
                        uiStyle: mainWindow.effectiveUiStyle
                        x: {
                            if (uiStyle === "tvos") return Math.round(parent.width * 0.958 - width)
                            return parent.width - width - 8
                        }
                        y: {
                            if (uiStyle === "tvos") return Math.round(parent.height * 0.962 - height)
                            return parent.height - height - 8
                        }
                        backdropSource: backdrop
                        liquidGlass: mainWindow.liquidGlass
                        windowHeight: mainWindow.uiHeight
                        tvButtonSize: playerColumn.remoteMenuButton.height
                        lyricsVisible: mainWindow.lyricsVisible
                        translationAvailable: mainWindow.hasTtmlAnnotations
                        translationEnabled: mainWindow.showPronunciation || mainWindow.showTranslation
                        lyricsFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "lyrics"
                        translationFocused: mainWindow.showPlayerRemoteFocus && mainWindow.remotePlayerTarget === "translation"
                        theme: appTheme
                        onToggleLyrics: mainWindow.lyricsVisible = !mainWindow.lyricsVisible
                        onOpenTranslateMenu: function (anchor) { mainWindow.openTranslateMenu(anchor, "top-end") }
                        z: 16
                    }

                    IosBottomBar {
                        id: iosBottomBar
                        layer.enabled: mainWindow.helloRevealProgress < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.helloRevealProgress }
                        visible: mainWindow.effectiveUiStyle === "ios" || mainWindow.effectiveUiStyle === "phone_landscape"
                        anchors.fill: parent
                        theme: appTheme
                        lyricsVisible: mainWindow.lyricsVisible
                        translationAvailable: mainWindow.hasTtmlAnnotations
                        translationEnabled: mainWindow.showPronunciation || mainWindow.showTranslation
                        controlsIdle: mainWindow.iosControlsIdle
                        isAndroid: mainWindow.isAndroid
                        phoneLandscape: mainWindow.effectiveUiStyle === "phone_landscape"
                        barX: playerColumn.phoneRightX
                        barWidth: playerColumn.phoneRightW
                        barCenterY: playerColumn.phoneActionsY
                        progressTop: playerColumn.remoteProgressBar.y
                        windowWidth: mainWindow.uiWidth
                        windowHeight: mainWindow.uiHeight
                        onToggleLyrics: mainWindow.lyricsVisible = !mainWindow.lyricsVisible
                        onOpenTranslateMenu: function (anchor) { mainWindow.openTranslateMenu(anchor, "top-start") }
                        z: 16
                    }

                    VolumePill {
                        id: volumePill
                        visible: mainWindow.effectiveUiStyle === "macos" && !mainWindow.helloActive
                        layer.enabled: mainWindow.helloRevealProgress < 1
                        layer.effect: HelloRevealEffect { progress: mainWindow.helloRevealProgress }
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.topMargin: 8
                        anchors.rightMargin: 8
                        backdropSource: backdrop
                        liquidGlass: mainWindow.liquidGlass
                        value: playerBackend.volume
                        theme: appTheme
                        onVolumeChanged: function (fraction) { playerBackend.setVolume(fraction) }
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
                        visible: mainWindow.controlsIdle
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
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    onOpenUpdateSheetRequested: {
                        settingsSheet.dismiss(0)
                        updateSheet.present()
                    }
                    z: 80
                }

                LyricsSheet {
                    id: lyricsSheet
                    objectName: "lyricsSheet"
                    theme: appTheme
                    appWindow: mainWindow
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
                    backdropSource: backdrop
                    sheetTheme: mainWindow.uiTheme
                    liquidGlass: mainWindow.liquidGlass
                    z: 82
                }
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

        ResizeHandles {
            visible: !mainWindow.isAndroid && !mainWindow.maximized && !mainWindow.fullscreen
            anchors.fill: parent
            window: mainWindow
            z: 100
        }
    }
}
