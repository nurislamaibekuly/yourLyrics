#pragma once

#include <QJsonArray>
#include <QObject>
#include <QSettings>
#include <QString>
#include <QUrl>
#include <QVariantList>

// Persistent user preferences backed by QSettings (~/Library/Preferences on macOS).
class AppSettings : public QObject
{
    Q_OBJECT
    // Platform
    Q_PROPERTY(bool isAndroidTv READ isAndroidTv CONSTANT)
    Q_PROPERTY(double displayCornerRadius READ displayCornerRadius NOTIFY displayCornerRadiusChanged)
    // Appearance
    Q_PROPERTY(QString uiStyle READ uiStyle WRITE setUiStyle NOTIFY uiStyleChanged)
    Q_PROPERTY(double uiScale READ uiScale WRITE setUiScale NOTIFY uiScaleChanged)
    Q_PROPERTY(QString uiTheme READ uiTheme WRITE setUiTheme NOTIFY uiThemeChanged)
    Q_PROPERTY(bool liquidGlass READ liquidGlass WRITE setLiquidGlass NOTIFY liquidGlassChanged)
    Q_PROPERTY(bool helloSeen READ helloSeen WRITE setHelloSeen NOTIFY helloSeenChanged)
    Q_PROPERTY(double glassAppearance READ glassAppearance WRITE setGlassAppearance NOTIFY glassAppearanceChanged)

    // Saved looks: layout, lyrics style, text, glass and artwork under one name.
    // Each is { id, name, uiStyle }.
    Q_PROPERTY(QVariantList looks READ looks NOTIFY looksChanged)
    // The look everything is set to right now, or empty.
    Q_PROPERTY(QString currentLook READ currentLook NOTIFY currentLookChanged)

    // Typography
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY fontFamilyChanged)
    Q_PROPERTY(int lyricsWeight READ lyricsWeight WRITE setLyricsWeight NOTIFY lyricsWeightChanged)
    Q_PROPERTY(QString lyricsTextCase READ lyricsTextCase WRITE setLyricsTextCase NOTIFY lyricsTextCaseChanged)
    Q_PROPERTY(double lyricsFontVh READ lyricsFontVh WRITE setLyricsFontVh NOTIFY lyricsFontVhChanged)
    Q_PROPERTY(double lyricsSpacing READ lyricsSpacing WRITE setLyricsSpacing NOTIFY lyricsSpacingChanged)

    // Window
    Q_PROPERTY(bool pinned READ pinned WRITE setPinned NOTIFY pinnedChanged)
    Q_PROPERTY(bool explicitBadge READ explicitBadge WRITE setExplicitBadge NOTIFY explicitBadgeChanged)
    Q_PROPERTY(bool explicitFilter READ explicitFilter WRITE setExplicitFilter NOTIFY explicitFilterChanged)

    // Backdrop & Artwork
    Q_PROPERTY(bool backdropPulse READ backdropPulse WRITE setBackdropPulse NOTIFY backdropPulseChanged)
    // The current line on top of other apps.
    Q_PROPERTY(bool floatingLyrics READ floatingLyrics WRITE setFloatingLyrics NOTIFY floatingLyricsChanged)
    // "dark", "light" or "cover"
    Q_PROPERTY(QString floatingStyle READ floatingStyle WRITE setFloatingStyle NOTIFY floatingStyleChanged)
    Q_PROPERTY(double floatingSize READ floatingSize WRITE setFloatingSize NOTIFY floatingSizeChanged)
    Q_PROPERTY(bool desktopWallpaper READ desktopWallpaper WRITE setDesktopWallpaper NOTIFY desktopWallpaperChanged)
    Q_PROPERTY(double loudnessGain READ loudnessGain WRITE setLoudnessGain NOTIFY loudnessGainChanged)
    Q_PROPERTY(bool animatedCovers READ animatedCovers WRITE setAnimatedCovers NOTIFY animatedCoversChanged)
    Q_PROPERTY(bool wideArtwork READ wideArtwork WRITE setWideArtwork NOTIFY wideArtworkChanged)
    // Ambient mode: "drift", "vinyl" or "night", and the minutes without input before it
    // opens by itself (0 = only from the menu).
    Q_PROPERTY(QString ambientScene READ ambientScene WRITE setAmbientScene NOTIFY ambientSceneChanged)
    Q_PROPERTY(int ambientMinutes READ ambientMinutes WRITE setAmbientMinutes NOTIFY ambientMinutesChanged)
    Q_PROPERTY(bool bleedArtwork READ bleedArtwork WRITE setBleedArtwork NOTIFY bleedArtworkChanged)

    // Developer options (unlocked by tapping the version in Settings)
    Q_PROPERTY(bool developerMode READ developerMode WRITE setDeveloperMode NOTIFY developerModeChanged)
    // -1 picks a random backdrop mesh each launch, 0-4 pins one.
    Q_PROPERTY(int backdropMesh READ backdropMesh WRITE setBackdropMesh NOTIFY backdropMeshChanged)
    Q_PROPERTY(bool backdropAlwaysWarp READ backdropAlwaysWarp WRITE setBackdropAlwaysWarp NOTIFY backdropAlwaysWarpChanged)
    Q_PROPERTY(bool backdropFlat READ backdropFlat WRITE setBackdropFlat NOTIFY backdropFlatChanged)
    Q_PROPERTY(bool showStats READ showStats WRITE setShowStats NOTIFY showStatsChanged)

    // Player buttons that are left out, as a list with commas: star, volume, airplay, queue.
    Q_PROPERTY(QString hiddenButtons READ hiddenButtons WRITE setHiddenButtons NOTIFY hiddenButtonsChanged)
    Q_PROPERTY(bool starShown READ starShown NOTIFY hiddenButtonsChanged)
    Q_PROPERTY(bool volumeShown READ volumeShown NOTIFY hiddenButtonsChanged)
    Q_PROPERTY(bool airplayShown READ airplayShown NOTIFY hiddenButtonsChanged)
    Q_PROPERTY(bool queueShown READ queueShown NOTIFY hiddenButtonsChanged)
    // Offers the Sing mode button (macOS only).
    Q_PROPERTY(bool singButton READ singButton WRITE setSingButton NOTIFY singButtonChanged)
    Q_PROPERTY(bool autoMix READ autoMix WRITE setAutoMix NOTIFY autoMixChanged)
    Q_PROPERTY(bool singVocalsOnly READ singVocalsOnly WRITE setSingVocalsOnly NOTIFY singVocalsOnlyChanged)

    // Lyrics
    Q_PROPERTY(QVariantList lyricsProviders READ lyricsProviders NOTIFY lyricsProvidersChanged)
    // How words move as they are sung: "macos", "macos15", "ios", "tvos", or "auto" to follow the layout.
    Q_PROPERTY(QString lyricsStyle READ lyricsStyle WRITE setLyricsStyle NOTIFY lyricsStyleChanged)
    // True when words move the iOS 27 way: chosen, or automatic on the iOS and iPadOS layouts.
    Q_PROPERTY(bool iosLyrics READ iosLyrics NOTIFY lyricsStyleChanged)
    // The same for the tvOS 27 way.
    Q_PROPERTY(bool tvLyrics READ tvLyrics NOTIFY lyricsStyleChanged)
    // Lines that move and look like Music on macOS 15, with switches of their own.
    Q_PROPERTY(bool oldMacLyrics READ oldMacLyrics NOTIFY lyricsStyleChanged)
    Q_PROPERTY(bool lineBlur READ lineBlur WRITE setLineBlur NOTIFY lineBlurChanged)
    Q_PROPERTY(bool lineScale READ lineScale WRITE setLineScale NOTIFY lineScaleChanged)
    Q_PROPERTY(bool lineFadeTransition READ lineFadeTransition WRITE setLineFadeTransition NOTIFY lineFadeTransitionChanged)
    Q_PROPERTY(bool enhancedLineContrast READ enhancedLineContrast WRITE setEnhancedLineContrast NOTIFY enhancedLineContrastChanged)
    Q_PROPERTY(bool fadeCompletedLines READ fadeCompletedLines WRITE setFadeCompletedLines NOTIFY fadeCompletedLinesChanged)
    // Word-by-word songs light up a whole line at a time.
    Q_PROPERTY(bool lineByLine READ lineByLine WRITE setLineByLine NOTIFY lineByLineChanged)
    Q_PROPERTY(bool accelerateFill READ accelerateFill WRITE setAccelerateFill NOTIFY accelerateFillChanged)
    Q_PROPERTY(int lyricsOffsetMs READ lyricsOffsetMs WRITE setLyricsOffsetMs NOTIFY lyricsOffsetMsChanged)
    Q_PROPERTY(bool tapToSeek READ tapToSeek WRITE setTapToSeek NOTIFY tapToSeekChanged)
    Q_PROPERTY(bool swapPronunciation READ swapPronunciation WRITE setSwapPronunciation NOTIFY swapPronunciationChanged)
    Q_PROPERTY(bool animatePronunciation READ animatePronunciation WRITE setAnimatePronunciation NOTIFY animatePronunciationChanged)
    Q_PROPERTY(bool compactPronunciation READ compactPronunciation WRITE setCompactPronunciation NOTIFY compactPronunciationChanged)
    Q_PROPERTY(bool pronounceLatinWords READ pronounceLatinWords WRITE setPronounceLatinWords NOTIFY pronounceLatinWordsChanged)

public:
    explicit AppSettings(QObject *parent = nullptr);

    bool isAndroidTv() const { return m_isAndroidTv; }
    double displayCornerRadius() const { return m_displayCornerRadius; }
    Q_INVOKABLE void refreshDisplayCornerRadius();

    QString uiStyle() const { return m_uiStyle; }
    void setUiStyle(const QString &style);
    double uiScale() const { return m_uiScale; }
    void setUiScale(double scale);
    // Layout the window actually shows ("ios", "phone_landscape", "ipados", ...)
    Q_INVOKABLE void setEffectiveUiStyle(const QString &style);

    QString uiTheme() const { return m_uiTheme; }
    void setUiTheme(const QString &theme);

    bool liquidGlass() const { return m_liquidGlass; }
    void setLiquidGlass(bool enabled);

    bool helloSeen() const { return m_helloSeen; }
    void setHelloSeen(bool seen);

    double glassAppearance() const { return m_glassAppearance; }
    void setGlassAppearance(double value);

    QString fontFamily() const { return m_fontFamily; }
    void setFontFamily(const QString &family);

    int lyricsWeight() const { return m_lyricsWeight; }
    void setLyricsWeight(int weight);

    QString lyricsTextCase() const { return m_lyricsTextCase; }
    void setLyricsTextCase(const QString &textCase);

    double lyricsFontVh() const { return m_lyricsFontVh; }
    void setLyricsFontVh(double vh);

    double lyricsSpacing() const { return m_lyricsSpacing; }
    void setLyricsSpacing(double spacing);

    bool pinned() const { return m_pinned; }
    bool explicitFilter() const { return m_explicitFilter; }
    bool explicitBadge() const { return m_explicitBadge; }
    void setExplicitBadge(bool enabled);
    void setExplicitFilter(bool enabled);
    Q_INVOKABLE bool hasProfanity(const QString &text) const;
    Q_INVOKABLE void copyToClipboard(const QString &text) const;
    Q_INVOKABLE QString clipboardText() const;
    // Fonts on this computer that can write Latin letters. "family:" and the name choose one.
    Q_INVOKABLE QStringList installedFonts() const;
    Q_INVOKABLE bool hasFont(const QString &name) const;

    bool developerMode() const { return m_developerMode; }
    void setDeveloperMode(bool enabled);
    int backdropMesh() const { return m_backdropMesh; }
    void setBackdropMesh(int mesh);
    bool backdropAlwaysWarp() const { return m_backdropAlwaysWarp; }
    void setBackdropAlwaysWarp(bool enabled);
    bool backdropFlat() const { return m_backdropFlat; }
    void setBackdropFlat(bool enabled);
    bool showStats() const { return m_showStats; }
    void setShowStats(bool enabled);
    // Back to the defaults for everything under Developer options except the unlock itself.
    Q_INVOKABLE void resetDeveloperOptions();
    void setPinned(bool enabled);

    bool backdropPulse() const { return m_backdropPulse; }
    void setBackdropPulse(bool enabled);
    bool floatingLyrics() const { return m_floatingLyrics; }
    void setFloatingLyrics(bool enabled);
    QString floatingStyle() const { return m_floatingStyle; }
    void setFloatingStyle(const QString &style);
    double floatingSize() const { return m_floatingSize; }
    void setFloatingSize(double size);
    bool desktopWallpaper() const { return m_desktopWallpaper; }
    void setDesktopWallpaper(bool enabled);

    double loudnessGain() const { return m_loudnessGain; }
    void setLoudnessGain(double gain);

    bool animatedCovers() const { return m_animatedCovers; }
    void setAnimatedCovers(bool enabled);

    bool bleedArtwork() const { return m_bleedArtwork; }
    void setBleedArtwork(bool enabled);
    // Immersive artwork without lyrics uses the album's wide photo when there is one.
    bool wideArtwork() const { return m_wideArtwork; }
    void setWideArtwork(bool enabled);

    QString ambientScene() const { return m_ambientScene; }
    void setAmbientScene(const QString &scene);
    int ambientMinutes() const { return m_ambientMinutes; }
    void setAmbientMinutes(int minutes);

    bool lineBlur() const { return m_lineBlur; }
    void setLineBlur(bool enabled);

    bool lineScale() const { return m_lineScale; }
    void setLineScale(bool enabled);

    bool lineFadeTransition() const { return m_lineFadeTransition; }
    void setLineFadeTransition(bool enabled);

    bool enhancedLineContrast() const { return m_enhancedLineContrast; }
    void setEnhancedLineContrast(bool enabled);

    bool fadeCompletedLines() const { return m_fadeCompletedLines; }
    void setFadeCompletedLines(bool enabled);

    bool lineByLine() const { return m_lineByLine; }
    void setLineByLine(bool enabled);
    bool accelerateFill() const { return m_accelerateFill; }
    void setAccelerateFill(bool enabled);

    int lyricsOffsetMs() const { return m_lyricsOffsetMs; }
    void setLyricsOffsetMs(int ms);

    QString hiddenButtons() const { return m_hiddenButtons.join(QLatin1Char(',')); }
    void setHiddenButtons(const QString &names);
    Q_INVOKABLE void showButton(const QString &name, bool shown);
    bool starShown() const { return !m_hiddenButtons.contains(QLatin1String("star")); }
    bool volumeShown() const { return !m_hiddenButtons.contains(QLatin1String("volume")); }
    bool airplayShown() const { return !m_hiddenButtons.contains(QLatin1String("airplay")); }
    bool queueShown() const { return !m_hiddenButtons.contains(QLatin1String("queue")); }
    bool singButton() const { return m_singButton; }
    void setSingButton(bool enabled);
    bool autoMix() const { return m_autoMix; }
    void setAutoMix(bool enabled);
    bool singVocalsOnly() const { return m_singVocalsOnly; }
    void setSingVocalsOnly(bool enabled);
    // Each layout remembers its own. tvOS starts with tvOS 27, the others with "auto".
    QString lyricsStyle() const { return m_lyricsStyle; }
    bool iosLyrics() const
    {
        const QString style = lyricsStyle();
        if (style != QLatin1String("auto"))
            return style == QLatin1String("ios");
        return m_effectiveUiStyle == QLatin1String("ios")
            || m_effectiveUiStyle == QLatin1String("ipados");
    }
    bool tvLyrics() const
    {
        const QString style = lyricsStyle();
        if (style != QLatin1String("auto"))
            return style == QLatin1String("tvos");
        return m_effectiveUiStyle == QLatin1String("tvos");
    }
    bool oldMacLyrics() const
    {
        const QString style = lyricsStyle();
        if (style != QLatin1String("auto"))
            return style == QLatin1String("macos15");
        return m_effectiveUiStyle == QLatin1String("macos_old");
    }
    void setLyricsStyle(const QString &style);
    bool tapToSeek() const { return m_tapToSeek; }
    void setTapToSeek(bool enabled);

    bool swapPronunciation() const { return m_swapPronunciation; }
    void setSwapPronunciation(bool enabled);

    bool animatePronunciation() const { return m_animatePronunciation; }
    void setAnimatePronunciation(bool enabled);
    bool compactPronunciation() const { return m_compactPronunciation; }
    void setCompactPronunciation(bool enabled);
    bool pronounceLatinWords() const { return m_pronounceLatinWords; }
    void setPronounceLatinWords(bool enabled);

    QVariantList lyricsProviders() const;
    Q_INVOKABLE void setLyricsProviderEnabled(const QString &id, bool enabled);
    Q_INVOKABLE void moveLyricsProvider(const QString &id, int direction);
    Q_INVOKABLE void resetLyricsProviders();

    QVariantList looks() const;
    QString currentLook() const;
    // Keeps everything as it is now under this name and returns its id.
    Q_INVOKABLE QString saveLook(const QString &name);
    Q_INVOKABLE void applyLook(const QString &id);
    Q_INVOKABLE void updateLook(const QString &id);
    Q_INVOKABLE void renameLook(const QString &id, const QString &name);
    Q_INVOKABLE void removeLook(const QString &id);
    // A look as a line of text to send to someone, and back. Takes the line out of whatever
    // was copied with it. Returns the look's id, or nothing if there is no look in there.
    Q_INVOKABLE QString lookCode(const QString &id) const;
    Q_INVOKABLE QString addLookCode(const QString &text);
    // The font a look asks for, if this computer doesn't have it.
    Q_INVOKABLE QString missingFont(const QString &id) const;

    Q_INVOKABLE void resetDefaults();
    Q_INVOKABLE void openCacheFolder();
    Q_INVOKABLE int clearCache();

signals:
    void looksChanged();
    void currentLookChanged();
    void uiStyleChanged();
    void uiScaleChanged();
    void uiThemeChanged();
    void liquidGlassChanged();
    void helloSeenChanged();
    void glassAppearanceChanged();
    void fontFamilyChanged();
    void lyricsWeightChanged();
    void lyricsTextCaseChanged();
    void lyricsFontVhChanged();
    void lyricsSpacingChanged();
    void pinnedChanged();
    void explicitFilterChanged();
    void explicitBadgeChanged();
    void developerModeChanged();
    void backdropMeshChanged();
    void backdropAlwaysWarpChanged();
    void backdropFlatChanged();
    void showStatsChanged();
    void backdropPulseChanged();
    void floatingLyricsChanged();
    void floatingStyleChanged();
    void floatingSizeChanged();
    void desktopWallpaperChanged();
    void loudnessGainChanged();
    void animatedCoversChanged();
    void bleedArtworkChanged();
    void wideArtworkChanged();
    void ambientSceneChanged();
    void ambientMinutesChanged();
    void lineBlurChanged();
    void lineScaleChanged();
    void lineFadeTransitionChanged();
    void enhancedLineContrastChanged();
    void fadeCompletedLinesChanged();
    void lineByLineChanged();
    void accelerateFillChanged();
    void lyricsOffsetMsChanged();
    void tapToSeekChanged();
    void lyricsStyleChanged();
    void hiddenButtonsChanged();
    void singButtonChanged();
    void singVocalsOnlyChanged();
    void autoMixChanged();
    void swapPronunciationChanged();
    void animatePronunciationChanged();
    void compactPronunciationChanged();
    void pronounceLatinWordsChanged();
    void lyricsProvidersChanged();
    void displayCornerRadiusChanged();

private:
    void saveLyricsProviders(const QStringList &preferences);
    qsizetype lyricsProviderIndex(const QString &id) const;
    bool isTvosStyle() const;
    bool isMobileStyle() const;
    QString lineScaleKey() const;
    QString lyricsToggleKey(const QString &name) const;
    QString contrastKey() const;
    void loadStyleLyricsSettings(bool emitSignals);
    // Immersive artwork, wide photos and the lyrics style belong to the layout.
    QString layoutKey(const QString &name) const;
    void loadLayoutSettings(bool emitSignals);
    qsizetype lookIndex(const QString &id) const;
    QString freeLookName(const QString &wanted, const QString &exceptId = {}) const;
    QJsonObject lookNow() const;
    void storeLooks();

    QSettings m_settings;
    QStringList m_lyricsProviderPreferences;
    bool m_isAndroidTv = false;
    double m_displayCornerRadius = 0.0;
    QString m_uiStyle;
    QString m_effectiveUiStyle;
    double m_uiScale = 1.0;
    QString m_uiTheme = QStringLiteral("dark");
    bool m_liquidGlass = true;
    bool m_helloSeen = false;
    double m_glassAppearance = 0.5;

    QString m_fontFamily = QStringLiteral("sf-pro");
    int m_lyricsWeight = 700;
    QString m_lyricsTextCase = QStringLiteral("original");
    double m_lyricsFontVh = 5.0;
    double m_lyricsSpacing = 1.0;

    bool m_pinned = false;
    bool m_explicitFilter = false;
    bool m_explicitBadge = true;

    bool m_backdropPulse = true;
    bool m_floatingLyrics = false;
    QString m_floatingStyle = QStringLiteral("dark");
    double m_floatingSize = 20.0;
    bool m_desktopWallpaper = false;
    double m_loudnessGain = 0.25;
    bool m_animatedCovers = true;
    bool m_bleedArtwork = true;
    bool m_wideArtwork = true;
    QString m_ambientScene = QStringLiteral("drift");
    int m_ambientMinutes = 0;

    bool m_lineBlur = true;
    bool m_lineScale = false;
    bool m_lineFadeTransition = true;
    bool m_enhancedLineContrast = true;
    bool m_fadeCompletedLines = false;
    bool m_lineByLine = false;
    bool m_accelerateFill = true;
    int m_lyricsOffsetMs = 0;
    bool m_tapToSeek = true;
    bool m_swapPronunciation = false;
    bool m_animatePronunciation = false;
    bool m_compactPronunciation = true;
    bool m_pronounceLatinWords = true;

    QString m_lyricsStyle = QStringLiteral("auto");
    QJsonArray m_looks;
    QStringList m_hiddenButtons;
    bool m_singButton = true;
    bool m_singVocalsOnly = false;
    bool m_autoMix = false;
    bool m_developerMode = false;
    int m_backdropMesh = -1;
    bool m_backdropAlwaysWarp = false;
    bool m_backdropFlat = false;
    bool m_showStats = false;
};
