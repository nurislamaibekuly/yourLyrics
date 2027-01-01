pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import "../solarium"

// GPU-accelerated Share Lyrics overlay (Solarium design + spring physics):
// - Pure synchronous reactive screen geometry tied directly to SheetView.sheetCardX/Y & progress,
//   eliminating any 1-frame lag or stutter between the rising sheet and the flying lyric pill.
// - Individual floating 20px-radius pill cards on the sheet surface; selected contiguous lines
//   morph smoothly into live screen-mapped animated AMLBG backdrop windows with 20px outer / 7px
//   inner joined corners (k=340, c=39, 35ms/row outward ripple stagger) and a subtle inner glass rim.
// - Per-line entrance cascade springs (2.0 -> 0.0, k=110, c=15, 40ms/row outward stagger,
//   offsetAbove=-10.2, offsetBelow=+34.0, opacity=clamp(3 - 1.5*sp, 0..1)).
// - Opening: a pill forms over the held line where it is, then glides to its row as the
//   sheet starts to rise on its usual spring, and the other rows follow.
SheetView {
    id: root

    required property var nowPlaying
    // The person's own title and artist for this song, or the player's.
    readonly property string shownTitle: (songFiles.namesRevision, songFiles.shownTitle(nowPlaying.title, nowPlaying.artist))
    readonly property string shownArtist: (songFiles.namesRevision, songFiles.shownArtist(nowPlaying.title, nowPlaying.artist))
    required property Item backdropSource

    title: "Share Lyrics"
    maxWidth: 440
    grabber: true
    scrollable: false
    dismissOnTap: true

    glideResponse: 0.42
    glideDimResponse: 0.3

    // Share overlay spring constants
    readonly property real flyResponse: 0.42
    readonly property real pillFormS: 0.32   // the pill forms over this time...
    readonly property real pillHoldS: 0.16   // ...and sets off halfway through
    readonly property real lineStiffness: 110.0
    readonly property real lineDamping: 15.0

    // While the sheet rises, its rows already stand where they will end up on screen, so the
    // held line lands among them and the sheet comes up behind. The sheet's heading shows only
    // once it has passed the held line, or the two would run through each other.
    property bool rising: false
    property real riseHeld: 0.0
    readonly property real riseShift: rising ? -sheetY : riseHeld
    headerOpacity: clearOfFlyer(sheetCardY + 64.0)
    readonly property real rowStaggerS: 0.04
    readonly property real offsetAbove: -10.2
    readonly property real offsetBelow: 34.0
    readonly property real pillGap: 8.0
    readonly property real pillOuterRadius: 20.0
    readonly property real pillInnerRadius: 7.0
    readonly property real selectStiffness: 340.0
    readonly property real selectDamping: 39.0
    readonly property real selectStaggerS: 0.035
    readonly property int maxChars: 300

    property var selectableLines: []
    // The song the lines are from, even if the next one starts meanwhile.
    property string songTitle: ""
    property string songArtist: ""
    readonly property string selectedText: selectedSlice().map(line => line.text).join("\n")
    readonly property bool lyricSaved: (favorites.revision, favorites.hasLyric(songTitle, songArtist, selectedText))
    property int rangeStart: -1
    property int rangeEnd: -1
    property int anchorPos: 0
    property Item anchorRowItem: null

    // Internal JS spring arrays (stepped at 240Hz inside FrameAnimation, zero QML model churn)
    property var lineSprings: []
    property var selStates: []
    property bool revealed: false
    property bool physicsActive: false
    property var pendingSourceGeom: null
    property bool launchPending: false

    // Synchronous reactive screen coordinates locked to SheetView.sheetCardY on the exact same frame
    readonly property real screenDpr: (Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 2.0) * appSettings.uiScale
    readonly property real _sceneScale: 1.0 - 0.08 * root.progress
    readonly property vector4d bgRect: Qt.vector4d(
        root.width * 0.5 * (1.0 - _sceneScale),
        8.0 * root.progress,
        Math.max(1.0, root.width * _sceneScale),
        Math.max(1.0, root.height * _sceneScale)
    )
    readonly property real stageOriginX: root.sheetCardX + stageWrap.x
    readonly property real stageOriginY: root.sheetCardY + root.contentTopOffset + stageWrap.y

    readonly property color pillIdleColor: root.groupBgColor
    readonly property color pillHoverColor: root.isDark ? "#38383b" : "#f5f5f8"
    readonly property vector4d pillIdleVec: Qt.vector4d(
        pillIdleColor.r, pillIdleColor.g, pillIdleColor.b, 1.0)
    readonly property vector4d pillHoverVec: Qt.vector4d(
        pillHoverColor.r, pillHoverColor.g, pillHoverColor.b, 1.0)

    // Flying held-line pill state (all geometry derived reactively from flyerProgress + sheetCardY)
    property bool flyerActive: false
    property bool flyerFirstTick: false
    property real flyerForm: 0.0
    property real flyerWait: 0.0
    property real flight: 0.0
    property real flightVel: 0.0
    readonly property real flyerProgress: 1.0 - Math.pow(1.0 - clamp01(flight), 3)
    property real flyerFromLeft: 0
    property real flyerFromTop: 0
    property real flyerFromRight: 1
    property real flyerFromBottom: 1
    property string flyerText: ""
    property bool flyerArabic: false
    property bool flyerAlignRight: false

    readonly property real anchorTargetX: stageOriginX + rowsCol.x + (anchorRowItem ? anchorRowItem.x : 0)
    // Where the row will be once the sheet is up, not where the rising sheet has it now.
    readonly property real anchorTargetY: stageOriginY - sheetY + rowsCol.y
        + (anchorRowItem ? anchorRowItem.y + anchorRowItem.animYOffset : 0) - stage.contentY
    readonly property real anchorTargetW: anchorRowItem ? Math.max(1.0, anchorRowItem.width) : Math.max(1.0, rowsCol.width)
    readonly property real anchorTargetH: anchorRowItem ? Math.max(1.0, anchorRowItem.height) : 48.0

    // In-place card keeps the held line's box
    readonly property real flyerLeft: lerp(flyerFromLeft, anchorTargetX, flyerProgress)
    readonly property real flyerTop: lerp(flyerFromTop, anchorTargetY, flyerProgress)
    readonly property real flyerRight: lerp(flyerFromRight, anchorTargetX + anchorTargetW, flyerProgress)
    readonly property real flyerBottom: lerp(flyerFromBottom, anchorTargetY + anchorTargetH, flyerProgress)
    readonly property real flyerW: Math.max(1.0, flyerRight - flyerLeft)
    readonly property real flyerH: Math.max(1.0, flyerBottom - flyerTop)
    readonly property real flyerRadius: lerp(10.0, pillOuterRadius, flyerProgress)
    // Ease shadow smoothly to 0 at arrival so handoff to anchorRow has zero pop
    readonly property real flyerShadowAlpha: flyerPlateAlpha * 0.42 * Math.pow(Math.max(0.0, 1.0 - flyerProgress), 1.6)
    readonly property real flyerPlateAlpha: clamp01(flyerForm * (20.0 / 9.0))
    readonly property real flyerTextOpacity: flyerPlateAlpha * flyerPlateAlpha
    readonly property real flyerTextWidth: Math.max(1.0, anchorTargetW - 36.0)
    // The text keeps the row's size and stays centred, so it lands on the row's own text.
    readonly property real flyerTextX: flyerAlignRight ? flyerW - 18.0 - flyerTextWidth : 18.0
    readonly property real flyerTextY: (anchorRowItem ? anchorRowItem.textY : 13.0) + (flyerH - anchorTargetH) * 0.5
    readonly property real flyerTextScale: Math.min(1.0,
        Math.max(1.0, flyerW - 36.0) / Math.max(1.0, flyerTextItem.contentWidth))

    // Limit toast & export button state
    property string toastMessage: "Up to " + maxChars + " characters"
    property bool toastVisible: false
    property bool actionBusy: false
    property string copyLabel: "Copy Image"
    property string saveLabel: "Save Image"

    readonly property int selectedCount: (selectableLines.length > 0 && rangeStart >= 0 && rangeEnd >= rangeStart)
        ? (rangeEnd - rangeStart + 1)
        : 0

    readonly property int selectedChars: {
        if (selectableLines.length === 0 || rangeStart < 0 || rangeEnd < rangeStart)
            return 0
        let chars = 0
        for (let k = rangeStart; k <= rangeEnd && k < selectableLines.length; ++k)
            chars += selectableLines[k].text.length
        return chars
    }

    function clearOfFlyer(bottom) {
        return rising && flyerActive ? clamp01((flyerTop - bottom) / 16.0) : 1.0
    }

    // The rows move with the sheet again from here on.
    function endRise() {
        if (!rising) return
        riseHeld = -sheetY
        rising = false
    }
    onDraggingChanged: {
        if (!dragging) return
        endRise()
        riseHome.restart()
    }
    NumberAnimation {
        id: riseHome
        target: root
        property: "riseHeld"
        to: 0.0
        duration: 160
        easing.type: Easing.OutCubic
    }

    function clamp01(v) { return v < 0 ? 0 : (v > 1 ? 1 : v) }
    function lerp(a, b, t) { return a + (b - a) * t }

    function stepDampedSpring(spring, target, k, c, dt) {
        let rest = dt
        while (rest > 0.0) {
            const h = Math.min(rest, 1.0 / 240.0)
            spring.v += (-k * (spring.x - target) - c * spring.v) * h
            spring.x += spring.v * h
            rest -= h
        }
    }

    function springSettled(spring, target, eps) {
        return Math.abs(spring.x - target) < eps && Math.abs(spring.v) < eps * 2.0
    }

    function containsArabic(text) {
        return /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/.test(String(text || ""))
    }

    function isRtl(text) {
        return /[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]/.test(String(text || ""))
    }

    function showLimitToast(msg) {
        toastMessage = (msg && msg.length > 0) ? msg : ("Up to " + maxChars + " characters")
        toastVisible = true
        limitToastTimer.restart()
    }

    function selectedSlice() {
        const out = []
        if (rangeStart < 0 || rangeEnd < rangeStart) return out
        for (let i = rangeStart; i <= rangeEnd && i < selectableLines.length; ++i)
            out.push(selectableLines[i])
        return out
    }

    function toggleSaved() {
        const lines = selectedSlice()
        if (lines.length === 0) return
        const saved = favorites.toggleLyric(songTitle, songArtist, selectedText, lines[0].time)
        showLimitToast(saved ? "Saved to Favorites" : "Removed from Favorites")
    }

    function isUsableGeom(from) {
        return Boolean(from) && (from.right - from.left) > 1 && (from.bottom - from.top) > 1
    }

    function openForLine(rawIndex, sourceGeom) {
        if (sheetState !== "closed") return
        const raw = nowPlaying.lyrics || []
        const list = []
        let targetPos = -1
        for (let i = 0; i < raw.length; ++i) {
            const line = raw[i]
            if (!line || line.isCredit || line.isBackground) continue
            const text = String(line.text || "").trim()
            if (!text.length) continue
            if (i === rawIndex)
                targetPos = list.length
            const arabic = containsArabic(text)
            const rtl = isRtl(text)
            const duet = Boolean(line.duet)
            list.push({
                index: i,
                text: text,
                time: Number(line.time) || 0,
                arabic: arabic,
                rtl: rtl,
                duet: duet,
                alignRight: (rtl && !duet) || (!rtl && duet)
            })
        }
        if (list.length === 0) return
        if (targetPos < 0) targetPos = 0

        copyResetTimer.stop()
        saveDismissTimer.stop()
        limitToastTimer.stop()
        toastVisible = false
        actionBusy = false
        copyLabel = "Copy Image"
        saveLabel = "Save Image"

        songTitle = nowPlaying.title
        songArtist = nowPlaying.artist
        anchorPos = targetPos
        anchorRowItem = null
        rangeStart = targetPos
        rangeEnd = targetPos
        revealed = false
        flyerActive = false
        flyerForm = 0.0
        pendingSourceGeom = sourceGeom || null

        const flies = isUsableGeom(sourceGeom)
        const ls = []
        const ss = []
        for (let pos = 0; pos < list.length; ++pos) {
            const isAnchor = pos === targetPos
            ls.push({
                x: flies && isAnchor ? 0.0 : 2.0,
                v: 0.0,
                target: flies && isAnchor ? 0.0 : 2.0,
                delay: 0.0,
                triggered: flies && isAnchor
            })
            ss.push({
                delay: 0.0,
                mask: { x: isAnchor ? 1.0 : 0.0, v: 0.0, target: isAnchor ? 1.0 : 0.0 },
                topR: { x: pillOuterRadius, v: 0.0, target: pillOuterRadius },
                botR: { x: pillOuterRadius, v: 0.0, target: pillOuterRadius }
            })
        }
        lineSprings = ls
        selStates = ss
        selectableLines = list
        launchPending = true
        physicsActive = true

        presentDelay = flies ? pillHoldS : 0
        riseHome.stop()
        riseHeld = 0.0
        rising = flies
        present()
        Qt.callLater(beginLaunchMotion)
    }

    function beginLaunchMotion() {
        if (!launchPending || sheetState !== "open") return
        launchPending = false

        // Force synchronous Column layout so every Repeater item has its real y & implicitHeight
        // before computing the initial centered scroll position and flying pill destination.
        rowsCol.forceLayout()

        const anchorRow = rowsRepeater.itemAt(anchorPos)
        anchorRowItem = anchorRow
        if (anchorRow && stage.height > 0) {
            let computedY = 0
            for (let k = 0; k < anchorPos; ++k) {
                const prev = rowsRepeater.itemAt(k)
                if (prev)
                    computedY += prev.height + pillGap
            }
            let totalH = 0
            for (let k = 0; k < rowsRepeater.count; ++k) {
                const it = rowsRepeater.itemAt(k)
                if (it)
                    totalH += it.height + (k + 1 < rowsRepeater.count ? pillGap : 0)
            }
            const rowY = (anchorRow.y > 0 || anchorPos === 0) ? anchorRow.y : computedY
            const contentH = Math.max(stage.contentHeight, totalH + 28)
            const rowTop = rowsCol.y + rowY
            const maxScroll = Math.max(0, contentH - stage.height)
            stage.cancelFlick()
            stage.contentY = clamp(rowTop - (stage.height - anchorRow.height) * 0.5, 0, maxScroll)
        }

        for (let pos = 0; pos < lineSprings.length; ++pos) {
            const row = rowsRepeater.itemAt(pos)
            if (!row) continue
            const isAnchor = pos === anchorPos
            row.animYOffset = (pos < anchorPos ? offsetAbove : offsetBelow) * lineSprings[pos].x
            row.animRowAlpha = clamp01(3.0 - 1.5 * lineSprings[pos].x)
            row.animMaskAlpha = isAnchor ? 1.0 : 0.0
            row.animTopRadius = pillOuterRadius
            row.animBottomRadius = pillOuterRadius
            row.isFlying = false
        }

        starGlass.syncSourceRect()
        copyGlass.syncSourceRect()
        saveGlass.syncSourceRect()

        const from = pendingSourceGeom
        pendingSourceGeom = null
        if (anchorRow && isUsableGeom(from)) {
            const item = selectableLines[anchorPos]
            const lp0 = root.mapFromItem(null, from.left, from.top)
            const lp1 = root.mapFromItem(null, from.right, from.bottom)
            flyerFromLeft = lp0.x
            flyerFromTop = lp0.y
            flyerFromRight = lp1.x
            flyerFromBottom = lp1.y
            flyerText = item.text
            flyerArabic = item.arabic
            flyerAlignRight = item.alignRight
            flyerForm = 0.0
            flyerWait = pillHoldS
            flight = 0.0
            flightVel = 0.0
            flyerFirstTick = true
            anchorRow.isFlying = true
            flyerActive = true
        } else {
            triggerRowCascade()
        }
    }

    function triggerRowCascade() {
        revealed = true
        for (let pos = 0; pos < lineSprings.length; ++pos) {
            if (lineSprings[pos].triggered) continue
            const spring = lineSprings[pos]
            const dist = pos < rangeStart ? (rangeStart - pos)
                : (pos > rangeEnd ? (pos - rangeEnd) : 0)
            spring.target = 0.0
            spring.delay = dist * rowStaggerS
            spring.triggered = true
        }
        physicsActive = true
    }

    function applySelection(staggerOrigin) {
        for (let pos = 0; pos < selStates.length; ++pos) {
            const selected = pos >= rangeStart && pos <= rangeEnd
            const joinedTop = selected && pos > rangeStart
            const joinedBottom = selected && pos < rangeEnd
            const s = selStates[pos]
            s.mask.target = selected ? 1.0 : 0.0
            s.topR.target = joinedTop ? pillInnerRadius : pillOuterRadius
            s.botR.target = joinedBottom ? pillInnerRadius : pillOuterRadius
            s.delay = (staggerOrigin === null || staggerOrigin === undefined)
                ? 0.0
                : Math.abs(pos - staggerOrigin) * selectStaggerS
        }
        physicsActive = true
    }

    // Line range selection logic
    function selectLine(pos) {
        if (actionBusy || pos < 0 || pos >= selectableLines.length) return
        const prevStart = rangeStart
        const prevEnd = rangeEnd
        let nextStart = rangeStart
        let nextEnd = rangeEnd

        if (pos >= rangeStart && pos <= rangeEnd) {
            if (rangeStart === rangeEnd) return
            if (pos === rangeStart) nextStart = rangeStart + 1
            else if (pos === rangeEnd) nextEnd = rangeEnd - 1
            else if (pos - rangeStart <= rangeEnd - pos) nextStart = pos
            else nextEnd = pos
        } else {
            nextStart = Math.min(rangeStart, pos)
            nextEnd = Math.max(rangeEnd, pos)
        }

        let nextChars = 0
        for (let k = nextStart; k <= nextEnd; ++k)
            nextChars += selectableLines[k].text.length
        if (nextChars > maxChars) {
            showLimitToast()
            return
        }

        const staggerOrigin = pos > prevEnd ? prevEnd
            : (pos < prevStart ? prevStart : pos)
        rangeStart = nextStart
        rangeEnd = nextEnd
        applySelection(staggerOrigin)
    }

    function stopFlyer() {
        if (!flyerActive) return
        flyerActive = false
        // When the sheet closes before the pill has landed, its place in the sheet stays empty.
        if (anchorRowItem && sheetState === "open")
            anchorRowItem.isFlying = false
    }

    onSheetStateChanged: {
        if (sheetState === "closing") {
            launchPending = false
            endRise()
        } else if (sheetState === "closed") {
            launchPending = false
            stopFlyer()
            anchorRowItem = null
            physicsActive = false
            copyResetTimer.stop()
            saveDismissTimer.stop()
            limitToastTimer.stop()
            toastVisible = false
            actionBusy = false
            selectableLines = []
            lineSprings = []
            selStates = []
        }
    }

    Timer {
        id: limitToastTimer
        interval: 1600
        onTriggered: root.toastVisible = false
    }

    Timer {
        id: copyResetTimer
        interval: 1400
        onTriggered: root.copyLabel = "Copy Image"
    }

    Timer {
        id: saveDismissTimer
        interval: 260
        onTriggered: {
            if (root.sheetState === "open")
                root.dismiss(0)
        }
    }

    Connections {
        target: shareLyricsExporter
        function onCopyFinished(ok) {
            root.actionBusy = false
            if (ok && root.sheetState !== "closed") {
                root.copyLabel = "Copied"
                copyResetTimer.restart()
            } else {
                root.copyLabel = "Copy Image"
                if (!ok && root.sheetState !== "closed")
                    root.showLimitToast("Could not create the image. Try again.")
            }
        }
        function onSaveFinished(ok, cancelled, message) {
            root.actionBusy = false
            if (ok && root.sheetState !== "closed") {
                root.saveLabel = "Saved"
                saveDismissTimer.restart()
            } else {
                root.saveLabel = "Save Image"
                if (!cancelled && root.sheetState !== "closed")
                    root.showLimitToast(message || "Could not create the image. Try again.")
            }
        }
    }

    // Single shared live GPU capture of the animated AMLBG Backdrop behind the sheet.
    ShaderEffectSource {
        id: backdropCaptureSource
        visible: false
        sourceItem: root.backdropSource
        live: root.visible && root.backdropSource !== null
        hideSource: false
        smooth: true
        textureSize: {
            const bw = root.backdropSource ? root.backdropSource.width : 512
            const bh = root.backdropSource ? root.backdropSource.height : 512
            const s = Math.min(1.0, 1024.0 / Math.max(1.0, bw, bh))
            return Qt.size(Math.max(16, Math.round(bw * s)), Math.max(16, Math.round(bh * s)))
        }
    }

    // Monotonic vsync frame loop: only runs while springs or held-line flight are active.
    // Screen coordinates (bgRect, stageOrigin, flyerLeft/Top) are pure reactive bindings on sheetCardY.
    FrameAnimation {
        running: root.visible && (root.physicsActive || root.flyerActive)
        onTriggered: {
            const dt = Math.min(0.033, Math.max(0.0, frameTime))
            let busy = false

            if (root.flyerActive) {
                // Closing before it has landed: it turns around and fades.
                const closing = root.sheetState !== "open"
                const step = root.flyerFirstTick ? Math.min(dt, 1.0 / 120.0) : dt
                root.flyerFirstTick = false
                root.flyerForm = root.clamp01(root.flyerForm + (closing ? -step : step) / root.pillFormS)
                let move = step
                if (root.flyerWait > 0.0) {
                    root.flyerWait -= step
                    move = Math.max(0.0, -root.flyerWait)
                }
                if (move > 0.0) {
                    const next = root.criticalStep(root.flight, root.flightVel, closing ? 0 : 1, root.flyResponse, move)
                    root.flight = next[0]
                    root.flightVel = next[1]
                }
                // The other rows open around the pill as soon as the list's top edge has passed it.
                if (!closing && !root.revealed && root.stageOriginY < root.flyerTop)
                    root.triggerRowCascade()
                if (root.dragging && !root.revealed)
                    root.triggerRowCascade()
                // It becomes part of the sheet once both have arrived.
                if (root.dragging || (closing ? root.flyerForm <= 0.0
                        : root.flight >= 0.95 && root.presentWait <= 0 && Math.abs(root.sheetY) < 0.6)) {
                    root.endRise()
                    if (!closing && !root.dragging) root.riseHeld = 0.0
                    root.stopFlyer()
                } else {
                    busy = true
                }
            } else if (!root.revealed && !root.launchPending) {
                root.triggerRowCascade()
                busy = true
            }

            if (root.revealed || root.flyerActive) {
                for (let pos = 0; pos < root.lineSprings.length; ++pos) {
                    const sp = root.lineSprings[pos]
                    if (!sp.triggered) continue
                    let stepDt = dt
                    if (sp.delay > 0.0) {
                        sp.delay -= dt
                        if (sp.delay > 0.0) {
                            busy = true
                            continue
                        }
                        stepDt = -sp.delay
                        sp.delay = 0.0
                    }
                    if (!root.springSettled(sp, sp.target, 0.005)) {
                        root.stepDampedSpring(sp, sp.target, root.lineStiffness, root.lineDamping, stepDt)
                        if (root.springSettled(sp, sp.target, 0.005)) {
                            sp.x = sp.target
                            sp.v = 0.0
                        } else {
                            busy = true
                        }
                    }
                    const row = rowsRepeater.itemAt(pos)
                    if (row) {
                        const yOff = (pos < root.anchorPos ? root.offsetAbove : root.offsetBelow) * sp.x
                        row.animYOffset = Math.abs(yOff) < 0.05 ? 0.0 : yOff
                        row.animRowAlpha = root.clamp01(3.0 - 1.5 * sp.x)
                    }
                }
            }

            for (let pos = 0; pos < root.selStates.length; ++pos) {
                const s = root.selStates[pos]
                let stepDt = dt
                if (s.delay > 0.0) {
                    s.delay -= dt
                    if (s.delay > 0.0) {
                        busy = true
                        continue
                    }
                    stepDt = -s.delay
                    s.delay = 0.0
                }
                let changed = false
                const pairs = [
                    [s.mask, 0.004],
                    [s.topR, 0.04],
                    [s.botR, 0.04]
                ]
                for (let i = 0; i < pairs.length; ++i) {
                    const prop = pairs[i][0]
                    const eps = pairs[i][1]
                    if (!root.springSettled(prop, prop.target, eps)) {
                        root.stepDampedSpring(prop, prop.target, root.selectStiffness, root.selectDamping, stepDt)
                        changed = true
                        if (root.springSettled(prop, prop.target, eps)) {
                            prop.x = prop.target
                            prop.v = 0.0
                        } else {
                            busy = true
                        }
                    }
                }
                if (changed) {
                    const row = rowsRepeater.itemAt(pos)
                    if (row) {
                        row.animMaskAlpha = root.clamp01(s.mask.x)
                        row.animTopRadius = Math.max(0.0, s.topR.x)
                        row.animBottomRadius = Math.max(0.0, s.botR.x)
                    }
                }
            }

            root.physicsActive = busy
        }
    }

    // ---- Sheet content: pinned summary, status, floating-pill scrolling stage, toast, glass actions ----
    Item {
        id: shareRoot
        width: parent.width
        height: root.viewportHeight

        // Clean backdrop host for Liquid Glass action buttons (sibling, zero recursive capture)
        Item {
            id: glassBackdropHost
            anchors.fill: parent

            Rectangle {
                anchors.fill: parent
                color: root.bgColor
            }

            // 1. Track Summary Card (.share-lyrics-summary)
            SmoothRect {
                id: summaryGroup
                opacity: root.clearOfFlyer(root.sheetCardY + root.contentTopOffset + y + height)
                anchors.top: parent.top
                anchors.topMargin: 6
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                height: 76
                radius: 24
                color: root.groupBgColor
                antialiasing: true

                Item {
                    id: coverBox
                    width: 48
                    height: 48
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter

                    SmoothRect {
                        anchors.fill: parent
                        radius: 10
                        color: "#2e787880"
                    }

                    SmoothRect {
                        id: coverMask
                        anchors.fill: parent
                        radius: 10
                        color: "white"
                        antialiasing: true
                        visible: false
                        layer.enabled: true
                        layer.smooth: true
                        layer.textureSize: Qt.size(
                            Math.max(1, Math.ceil(width * root.screenDpr)),
                            Math.max(1, Math.ceil(height * root.screenDpr)))
                    }

                    Image {
                        anchors.fill: parent
                        source: (root.nowPlaying.artwork && root.nowPlaying.artwork.length > 0)
                            ? root.nowPlaying.artwork
                            : "qrc:/shared/fallback.png"
                        sourceSize: Qt.size(Math.round(48 * root.screenDpr), Math.round(48 * root.screenDpr))
                        fillMode: Image.PreserveAspectCrop
                        smooth: true
                        mipmap: true
                        layer.enabled: true
                        layer.smooth: true
                        layer.textureSize: Qt.size(
                            Math.max(1, Math.ceil(width * root.screenDpr)),
                            Math.max(1, Math.ceil(height * root.screenDpr)))
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: coverMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                    }

                    SmoothRect {
                        anchors.fill: parent
                        radius: 10
                        color: "transparent"
                        border.width: 0.5
                        border.color: root.isDark ? "#24ffffff" : "#1a000000"
                        antialiasing: true
                    }
                }

                Column {
                    anchors.left: coverBox.right
                    anchors.leftMargin: 14
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3

                    Text {
                        width: parent.width
                        text: (root.shownTitle.length > 0)
                            ? root.shownTitle
                            : "Your lyrics"
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.42
                        elide: Text.ElideRight
                    }

                    FadedText {
                        width: parent.width
                        visible: text.length > 0
                        text: root.shownArtist
                        color: root.inkColor
                        opacity: 0.55
                        font.family: root.theme.fontFamily
                        font.pixelSize: 14
                        font.weight: Font.Normal
                        elide: Text.ElideRight
                    }
                }
            }

            // 2. Selection Status Block (.share-lyrics-selection)
            Column {
                id: selectionBlock
                opacity: root.clearOfFlyer(root.sheetCardY + root.contentTopOffset + y + height)
                anchors.top: summaryGroup.bottom
                anchors.topMargin: 14
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 4

                Item {
                    width: parent.width
                    height: Math.max(countText.implicitHeight, charsText.implicitHeight)

                    Text {
                        id: countText
                        anchors.left: parent.left
                        anchors.right: charsText.left
                        anchors.rightMargin: 12
                        anchors.baseline: charsText.baseline
                        text: root.selectedCount === 1
                            ? "1 line selected"
                            : (root.selectedCount + " lines selected")
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }

                    FadedText {
                        id: charsText
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.selectedChars + " / " + root.maxChars + " characters"
                        color: root.selectedChars > root.maxChars ? "#ff453a" : root.inkColor
                        opacity: root.selectedChars > root.maxChars ? 1.0 : 0.55
                        font.family: root.theme.fontFamily
                        font.pixelSize: 13
                        font.weight: Font.Normal
                        font.features: ({ "tnum": 1 })
                    }
                }

                FadedText {
                    width: parent.width
                    text: Qt.platform.os === "android"
                        ? "Tap lines to select."
                        : "Click lines to select."
                    color: root.inkColor
                    opacity: 0.52
                    font.family: root.theme.fontFamily
                    font.pixelSize: 13
                    font.weight: Font.Normal
                }
            }

            // 3. Scrollable Floating-Pill Lyric Picker Stage (transparent stage, crisp 20px/7px pills)
            Item {
                id: stageWrap
                anchors.top: selectionBlock.bottom
                anchors.topMargin: 6
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 18
                anchors.rightMargin: 18
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 76 // 20 bottom + 46 actions + 10 gap

                Flickable {
                    id: stage
                    anchors.fill: parent
                    clip: true
                    enabled: !root.actionBusy
                    contentWidth: width
                    contentHeight: rowsCol.implicitHeight + 28
                    boundsBehavior: Flickable.DragAndOvershootBounds
                    flickableDirection: Flickable.VerticalFlick
                    pressDelay: Qt.platform.os === "android" ? 80 : 0

                    // Top & bottom 18px linear fade mask matching legacy v0.4.2 share-lyrics-stage-wrap
                    layer.enabled: width > 0 && height > 0
                    layer.smooth: true
                    layer.textureSize: Qt.size(
                        Math.max(1, Math.ceil(width * root.screenDpr)),
                        Math.max(1, Math.ceil(height * root.screenDpr)))
                    layer.effect: ShaderEffect {
                        property vector2d size: Qt.vector2d(stage.width, stage.height)
                        property real radius: 0.0
                        property real fadePx: 18.0
                        property real dpr: root.screenDpr
                        vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                        fragmentShader: "qrc:/shaders/share_stage_mask.frag.qsb"
                    }

                    Column {
                        id: rowsCol
                        x: 0
                        y: 14
                        width: stage.width
                        spacing: root.pillGap
                        transform: Translate { y: root.riseShift }

                        Repeater {
                            id: rowsRepeater
                            model: root.selectableLines

                            delegate: Item {
                                id: rowItem

                                required property var modelData
                                required property int index

                                property real animYOffset: (index < root.anchorPos
                                    ? root.offsetAbove : root.offsetBelow) * 2.0
                                property real animRowAlpha: 0.0
                                property real animMaskAlpha: index === root.anchorPos ? 1.0 : 0.0
                                property real animTopRadius: root.pillOuterRadius
                                property real animBottomRadius: root.pillOuterRadius
                                property bool isFlying: false
                                readonly property bool isSelected: index >= root.rangeStart && index <= root.rangeEnd
                                readonly property real visualTopInStage: rowsCol.y + y + animYOffset + root.riseShift - stage.contentY
                                readonly property bool inViewport: (visualTopInStage + height) >= -24
                                    && visualTopInStage <= (stage.height + 24)

                                width: rowsCol.width
                                height: Math.round(lineText.implicitHeight + 26)
                                // lineHeight 1.3 puts its extra leading below each line;
                                // shift the text down by half of it so it sits centred.
                                readonly property real textY: 13 + Math.round(rowMetrics.height * 0.15)

                                FontMetrics {
                                    id: rowMetrics
                                    font: lineText.font
                                }
                                // Keep layout slot while flying (matches CSS visibility: hidden)
                                opacity: isFlying ? 0.0 : 1.0
                                transformOrigin: Item.Center
                                scale: rowMouse.pressed ? 0.986 : 1.0
                                Behavior on scale {
                                    NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
                                }

                                // Every visible lyric line renders as its own crisp SDF pill:
                                // unselected = Solarium group card; selected = live screen-mapped animated backdrop.
                                ShaderEffect {
                                    id: pillShader
                                    x: 0
                                    y: rowItem.animYOffset
                                    width: rowItem.width
                                    height: rowItem.height
                                    visible: rowItem.inViewport && !rowItem.isFlying && rowItem.animRowAlpha > 0.005
                                    blending: true
                                    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
                                    fragmentShader: "qrc:/shaders/share_pill.frag.qsb"

                                    property var backdropTex: backdropCaptureSource
                                    property vector4d pillRect: Qt.vector4d(
                                        root.stageOriginX + rowsCol.x + rowItem.x,
                                        root.stageOriginY + rowsCol.y + rowItem.y + rowItem.animYOffset + root.riseShift - stage.contentY,
                                        rowItem.width,
                                        rowItem.height
                                    )
                                    property vector4d bgRect: root.bgRect
                                    property vector4d unselectedColor: (rowMouse.containsMouse && !rowItem.isSelected)
                                        ? root.pillHoverVec
                                        : root.pillIdleVec
                                    property real topRadius: rowItem.animTopRadius
                                    property real bottomRadius: rowItem.animBottomRadius
                                    property real maskAlpha: rowItem.animMaskAlpha
                                    property real rowAlpha: rowItem.animRowAlpha
                                    property real hasBackdrop: root.backdropSource !== null ? 1.0 : 0.0
                                    property real dpr: root.screenDpr
                                }

                                // Soft text shadow matching CSS `text-shadow: 0 1px 6px rgba(0,0,0,0.28)`
                                Text {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 18
                                    anchors.rightMargin: 18
                                    y: rowItem.textY + rowItem.animYOffset + 1
                                    text: rowItem.modelData.text
                                    color: "#000000"
                                    opacity: rowItem.animRowAlpha * rowItem.animMaskAlpha * 0.28
                                    visible: rowItem.inViewport && !rowItem.isFlying && opacity > 0.01
                                    font: lineText.font
                                    lineHeight: 1.3
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: lineText.horizontalAlignment
                                }

                                Text {
                                    id: lineText
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 18
                                    anchors.rightMargin: 18
                                    y: rowItem.textY + rowItem.animYOffset
                                    visible: rowItem.inViewport && rowItem.animRowAlpha > 0.005
                                    readonly property real idleOpacity: root.isDark ? 0.78 : 0.84
                                    opacity: rowItem.animRowAlpha * (idleOpacity + (1.0 - idleOpacity) * rowItem.animMaskAlpha)
                                    text: rowItem.modelData.text
                                    color: rowItem.isSelected ? "#ffffff" : root.inkColor
                                    Behavior on color {
                                        ColorAnimation { duration: 180; easing.type: Easing.InOutQuad }
                                    }
                                    font.family: rowItem.modelData.arabic
                                        ? root.theme.arabicFontFamily
                                        : root.theme.fontFamily
                                    font.pixelSize: 17
                                    font.weight: Font.DemiBold
                                    lineHeight: 1.3
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: rowItem.modelData.alignRight
                                        ? Text.AlignRight
                                        : Text.AlignLeft
                                }

                                MouseArea {
                                    id: rowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.selectLine(rowItem.index)
                                }
                            }
                        }
                    }
                }
            }
        }

        // 4. Floating Limit Toast (.share-lyrics-limit-toast)
        Rectangle {
            id: limitToast
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 76
            width: Math.min(parent.width - 48, toastText.implicitWidth + 28)
            height: toastText.implicitHeight + 14
            radius: height * 0.5
            color: "#e0141416"
            border.width: 0.5
            border.color: "#24ffffff"
            antialiasing: true
            z: 3
            opacity: root.toastVisible ? 1.0 : 0.0
            visible: opacity > 0.005
            Behavior on opacity {
                NumberAnimation { duration: 200; easing.type: Easing.InOutQuad }
            }
            transform: Translate {
                y: root.toastVisible ? 0 : 8
                Behavior on y {
                    NumberAnimation {
                        duration: 240
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: [0.22, 1, 0.36, 1, 1, 1]
                    }
                }
            }

            Text {
                id: toastText
                anchors.centerIn: parent
                width: Math.min(implicitWidth, shareRoot.width - 76)
                horizontalAlignment: Text.AlignHCenter
                text: root.toastMessage
                color: "#ffffff"
                font.family: root.theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
        }

        // 5. Pinned Liquid Glass Action Buttons (.share-lyrics-actions)
        Row {
            id: actionsRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 18
            anchors.rightMargin: 18
            anchors.bottomMargin: 20
            height: 46
            spacing: 10
            z: 2

            // Keeps the picked lines in Favorites
            Item {
                id: starBtn
                objectName: "saveLyricButton"
                width: 46
                height: 46
                Accessible.role: Accessible.CheckBox
                Accessible.name: "Save lyric"
                Accessible.checked: root.lyricSaved
                Accessible.onPressAction: root.toggleSaved()

                transform: [
                    Scale {
                        origin.x: starBtn.width * 0.5
                        origin.y: starBtn.height * 0.5
                        xScale: root.liquidGlass ? starGlass.hostScaleX : (starMouse.pressed ? 0.94 : 1.0)
                        yScale: root.liquidGlass ? starGlass.hostScaleY : (starMouse.pressed ? 0.94 : 1.0)
                    },
                    Translate {
                        x: root.liquidGlass ? starGlass.hostTx : 0
                        y: root.liquidGlass ? starGlass.hostTy : 0
                    }
                ]

                LiquidGlassView {
                    id: starGlass
                    anchors.fill: parent
                    visible: root.liquidGlass
                    backdropSource: glassBackdropHost
                    material: "regular"
                    dark: root.isDark
                    cornerRadius: 23
                    capturePad: 18
                    pressScaleAmount: 0.1
                }

                Rectangle {
                    anchors.fill: parent
                    visible: !root.liquidGlass
                    radius: 23
                    color: starMouse.pressed
                        ? (root.isDark ? "#40787880" : "#2e787880")
                        : root.groupBgColor
                    antialiasing: true
                }

                Image {
                    anchors.centerIn: parent
                    width: 21
                    height: 21
                    source: root.lyricSaved ? "qrc:/icons/star-filled.svg" : "qrc:/icons/star.svg"
                    sourceSize: Qt.size(84, 84)
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: Qt.size(84, 84)
                    layer.effect: MultiEffect { colorization: 1; colorizationColor: root.inkColor }
                }

                MouseArea {
                    preventStealing: true
                    id: starMouse
                    anchors.fill: parent
                    enabled: root.selectedCount > 0
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPressed: function (ev) {
                        const g = mapToItem(root, ev.x, ev.y)
                        starGlass.beginPress(g.x, g.y, ev.x, ev.y)
                    }
                    onPositionChanged: function (ev) {
                        if (!pressed) return
                        const g = mapToItem(root, ev.x, ev.y)
                        starGlass.updatePress(g.x, g.y, ev.x, ev.y)
                    }
                    onReleased: starGlass.endPress()
                    onCanceled: starGlass.endPress()
                    onClicked: root.toggleSaved()
                }
            }

            // Secondary button: Copy Image
            Item {
                id: copyBtn
                width: (actionsRow.width - starBtn.width - 20) * 0.5
                height: 46
                opacity: root.actionBusy ? 0.5 : 1.0
                Behavior on opacity { NumberAnimation { duration: 140 } }

                transform: [
                    Scale {
                        origin.x: copyBtn.width * 0.5
                        origin.y: copyBtn.height * 0.5
                        xScale: root.liquidGlass ? copyGlass.hostScaleX : (copyMouse.pressed ? 0.97 : 1.0)
                        yScale: root.liquidGlass ? copyGlass.hostScaleY : (copyMouse.pressed ? 0.97 : 1.0)
                    },
                    Translate {
                        x: root.liquidGlass ? copyGlass.hostTx : 0
                        y: root.liquidGlass ? copyGlass.hostTy : 0
                    }
                ]

                LiquidGlassView {
                    id: copyGlass
                    anchors.fill: parent
                    visible: root.liquidGlass
                    backdropSource: glassBackdropHost
                    material: "regular"
                    dark: root.isDark
                    cornerRadius: 23
                    capturePad: 18
                    pressScaleAmount: 0.06
                }

                Rectangle {
                    anchors.fill: parent
                    visible: !root.liquidGlass
                    radius: 23
                    color: copyMouse.pressed
                        ? (root.isDark ? "#40787880" : "#2e787880")
                        : root.groupBgColor
                    antialiasing: true
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 9

                    Canvas {
                        visible: copyBtn.width > 124 // else the words need the room
                        width: 19
                        height: 19
                        anchors.verticalCenter: parent.verticalCenter
                        property color strokeColor: root.inkColor
                        onStrokeColorChanged: requestPaint()
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.save()
                            ctx.scale(width / 24.0, height / 24.0)
                            ctx.strokeStyle = strokeColor
                            ctx.lineWidth = 1.7
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.roundedRect(8, 8, 12, 13, 2, 2)
                            ctx.stroke()
                            ctx.beginPath()
                            ctx.moveTo(16, 8)
                            ctx.lineTo(16, 5)
                            ctx.arcTo(16, 3, 14, 3, 2)
                            ctx.lineTo(5, 3)
                            ctx.arcTo(3, 3, 3, 5, 2)
                            ctx.lineTo(3, 14)
                            ctx.arcTo(3, 16, 5, 16, 2)
                            ctx.lineTo(8, 16)
                            ctx.stroke()
                            ctx.restore()
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.copyLabel
                        color: root.inkColor
                        font.family: root.theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                }

                MouseArea {
                    preventStealing: true   // keep drags on the glass, not the lyrics scroller
                    id: copyMouse
                    anchors.fill: parent
                    enabled: !root.actionBusy && root.selectedCount > 0
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPressed: function (ev) {
                        const g = mapToItem(root, ev.x, ev.y)
                        copyGlass.beginPress(g.x, g.y, ev.x, ev.y)
                    }
                    onPositionChanged: function (ev) {
                        if (!pressed) return
                        const g = mapToItem(root, ev.x, ev.y)
                        copyGlass.updatePress(g.x, g.y, ev.x, ev.y)
                    }
                    onReleased: copyGlass.endPress()
                    onCanceled: copyGlass.endPress()
                    onClicked: {
                        copyResetTimer.stop()
                        root.actionBusy = true
                        root.copyLabel = "Copying…"
                        shareLyricsExporter.copyImage(
                            root.backdropSource,
                            root.selectedSlice(),
                            root.shownTitle,
                            root.shownArtist,
                            root.theme.fontFamily,
                            root.theme.arabicFontFamily
                        )
                    }
                }
            }

            // Primary button: Save Image
            Item {
                id: saveBtn
                width: copyBtn.width
                height: 46
                opacity: root.actionBusy ? 0.5 : 1.0
                Behavior on opacity { NumberAnimation { duration: 140 } }

                transform: [
                    Scale {
                        origin.x: saveBtn.width * 0.5
                        origin.y: saveBtn.height * 0.5
                        xScale: root.liquidGlass ? saveGlass.hostScaleX : (saveMouse.pressed ? 0.97 : 1.0)
                        yScale: root.liquidGlass ? saveGlass.hostScaleY : (saveMouse.pressed ? 0.97 : 1.0)
                    },
                    Translate {
                        x: root.liquidGlass ? saveGlass.hostTx : 0
                        y: root.liquidGlass ? saveGlass.hostTy : 0
                    }
                ]

                LiquidGlassView {
                    id: saveGlass
                    anchors.fill: parent
                    visible: root.liquidGlass
                    backdropSource: glassBackdropHost
                    material: "regular"
                    dark: root.isDark
                    cornerRadius: 23
                    capturePad: 18
                    pressScaleAmount: 0.06
                    tintColor: root.isDark ? [0.02, 0.48, 1.0, 0.82] : [0.0, 0.478, 1.0, 0.86]
                }

                Rectangle {
                    anchors.fill: parent
                    visible: !root.liquidGlass
                    radius: 23
                    color: saveMouse.pressed ? "#0066d6" : "#007aff"
                    antialiasing: true
                }

                Row {
                    anchors.centerIn: parent
                    spacing: 9

                    Canvas {
                        visible: copyBtn.width > 124 // else the words need the room
                        width: 19
                        height: 19
                        anchors.verticalCenter: parent.verticalCenter
                        onPaint: {
                            const ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            ctx.save()
                            ctx.scale(width / 24.0, height / 24.0)
                            ctx.strokeStyle = "#ffffff"
                            ctx.lineWidth = 1.7
                            ctx.lineCap = "round"
                            ctx.lineJoin = "round"
                            ctx.beginPath()
                            ctx.moveTo(12, 3)
                            ctx.lineTo(12, 15)
                            ctx.moveTo(8, 11)
                            ctx.lineTo(12, 15)
                            ctx.lineTo(16, 11)
                            ctx.moveTo(4, 15)
                            ctx.lineTo(4, 19)
                            ctx.arcTo(4, 21, 6, 21, 2)
                            ctx.lineTo(18, 21)
                            ctx.arcTo(20, 21, 20, 19, 2)
                            ctx.lineTo(20, 15)
                            ctx.stroke()
                            ctx.restore()
                        }
                    }

                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.saveLabel
                        color: "#ffffff"
                        font.family: root.theme.fontFamily
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                }

                MouseArea {
                    preventStealing: true   // keep drags on the glass, not the lyrics scroller
                    id: saveMouse
                    anchors.fill: parent
                    enabled: !root.actionBusy && root.selectedCount > 0
                    hoverEnabled: true
                    cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onPressed: function (ev) {
                        const g = mapToItem(root, ev.x, ev.y)
                        saveGlass.beginPress(g.x, g.y, ev.x, ev.y)
                    }
                    onPositionChanged: function (ev) {
                        if (!pressed) return
                        const g = mapToItem(root, ev.x, ev.y)
                        saveGlass.updatePress(g.x, g.y, ev.x, ev.y)
                    }
                    onReleased: saveGlass.endPress()
                    onCanceled: saveGlass.endPress()
                    onClicked: {
                        saveDismissTimer.stop()
                        root.actionBusy = true
                        root.saveLabel = "Saving…"
                        shareLyricsExporter.saveImage(
                            root.backdropSource,
                            root.selectedSlice(),
                            root.shownTitle,
                            root.shownArtist,
                            root.theme.fontFamily,
                            root.theme.arabicFontFamily
                        )
                    }
                }
            }
        }
    }

    // ---- Top-level unclipped held-line flying pill (.share-lyrics-flyer) ----
    // Position/size bind synchronously to SheetView.sheetCardY + flyerProgress -> zero frame lag!
    overlayData: Item {
        id: flyerOverlay
        visible: root.flyerActive
        x: root.flyerLeft
        y: root.flyerTop
        width: root.flyerW
        height: root.flyerH

        SoftShadow {
            anchors.fill: parent
            visible: root.flyerShadowAlpha > 0.004
            offsetY: 12 * (1.0 - root.flyerProgress)
            blur: 32
            spread: 0
            radius: root.flyerRadius
            color: Qt.rgba(0, 0, 0, root.flyerShadowAlpha)
        }

        // Screen-mapped live backdrop pill during flight (exact same shader as rowItem)
        ShaderEffect {
            anchors.fill: parent
            blending: true
            vertexShader: "qrc:/shaders/default_300es.vert.qsb"
            fragmentShader: "qrc:/shaders/share_pill.frag.qsb"

            property var backdropTex: backdropCaptureSource
            property vector4d pillRect: Qt.vector4d(root.flyerLeft, root.flyerTop, root.flyerW, root.flyerH)
            property vector4d bgRect: root.bgRect
            property vector4d unselectedColor: root.pillIdleVec
            property real topRadius: root.flyerRadius
            property real bottomRadius: root.flyerRadius
            property real maskAlpha: 1.0
            property real rowAlpha: root.flyerPlateAlpha
            property real hasBackdrop: root.backdropSource !== null ? 1.0 : 0.0
            property real dpr: root.screenDpr
        }

        // Clipped scaled lyric text matching anchorRow text pixel-for-pixel at flyerProgress == 1
        Item {
            anchors.fill: parent
            clip: true

            Text {
                x: root.flyerTextX
                y: root.flyerTextY + 1
                width: root.flyerTextWidth
                scale: root.flyerTextScale
                transformOrigin: root.flyerAlignRight ? Item.Right : Item.Left
                opacity: root.flyerTextOpacity * 0.28
                text: root.flyerText
                color: "#000000"
                font: flyerTextItem.font
                lineHeight: 1.3
                wrapMode: Text.Wrap
                horizontalAlignment: flyerTextItem.horizontalAlignment
            }

            Text {
                id: flyerTextItem
                x: root.flyerTextX
                y: root.flyerTextY
                width: root.flyerTextWidth
                scale: root.flyerTextScale
                transformOrigin: root.flyerAlignRight ? Item.Right : Item.Left
                opacity: root.flyerTextOpacity
                text: root.flyerText
                color: "#ffffff"
                font.family: root.flyerArabic ? root.theme.arabicFontFamily : root.theme.fontFamily
                font.pixelSize: 17
                font.weight: Font.DemiBold
                lineHeight: 1.3
                wrapMode: Text.Wrap
                horizontalAlignment: root.flyerAlignRight ? Text.AlignRight : Text.AlignLeft
            }
        }
    }
}
