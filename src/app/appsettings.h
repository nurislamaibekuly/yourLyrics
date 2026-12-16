#pragma once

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
    Q_PROPERTY(bool desktopWallpaper READ desktopWallpaper WRITE setDesktopWallpaper NOTIFY desktopWallpaperChanged)
    Q_PROPERTY(double loudnessGain READ loudnessGain WRITE setLoudnessGain NOTIFY loudnessGainChanged)
    Q_PROPERTY(bool animatedCovers READ animatedCovers WRITE setAnimatedCovers NOTIFY animatedCoversChanged)
    Q_PROPERTY(bool bleedArtwork READ bleedArtwork WRITE setBleedArtwork NOTIFY bleedArtworkChanged)

    // Lyrics
    Q_PROPERTY(QVariantList lyricsProviders READ lyricsProviders NOTIFY lyricsProvidersChanged)
    Q_PROPERTY(bool lineBlur READ lineBlur WRITE setLineBlur NOTIFY lineBlurChanged)
    Q_PROPERTY(bool lineScale READ lineScale WRITE setLineScale NOTIFY lineScaleChanged)
    Q_PROPERTY(bool lineFadeTransition READ lineFadeTransition WRITE setLineFadeTransition NOTIFY lineFadeTransitionChanged)
    Q_PROPERTY(bool enhancedLineContrast READ enhancedLineContrast WRITE setEnhancedLineContrast NOTIFY enhancedLineContrastChanged)
    Q_PROPERTY(bool fadeCompletedLines READ fadeCompletedLines WRITE setFadeCompletedLines NOTIFY fadeCompletedLinesChanged)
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
    void setPinned(bool enabled);

    bool backdropPulse() const { return m_backdropPulse; }
    void setBackdropPulse(bool enabled);
    bool desktopWallpaper() const { return m_desktopWallpaper; }
    void setDesktopWallpaper(bool enabled);

    double loudnessGain() const { return m_loudnessGain; }
    void setLoudnessGain(double gain);

    bool animatedCovers() const { return m_animatedCovers; }
    void setAnimatedCovers(bool enabled);

    bool bleedArtwork() const { return m_bleedArtwork; }
    void setBleedArtwork(bool enabled);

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

    bool accelerateFill() const { return m_accelerateFill; }
    void setAccelerateFill(bool enabled);

    int lyricsOffsetMs() const { return m_lyricsOffsetMs; }
    void setLyricsOffsetMs(int ms);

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

    Q_INVOKABLE void resetDefaults();
    Q_INVOKABLE void openCacheFolder();
    Q_INVOKABLE int clearCache();
    Q_INVOKABLE void pickLyricsFile();

signals:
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
    void backdropPulseChanged();
    void desktopWallpaperChanged();
    void loudnessGainChanged();
    void animatedCoversChanged();
    void bleedArtworkChanged();
    void lineBlurChanged();
    void lineScaleChanged();
    void lineFadeTransitionChanged();
    void enhancedLineContrastChanged();
    void fadeCompletedLinesChanged();
    void accelerateFillChanged();
    void lyricsOffsetMsChanged();
    void tapToSeekChanged();
    void swapPronunciationChanged();
    void animatePronunciationChanged();
    void compactPronunciationChanged();
    void pronounceLatinWordsChanged();
    void lyricsProvidersChanged();
    void lyricsFilePicked(const QUrl &url);
    void displayCornerRadiusChanged();

private:
    void saveLyricsProviders(const QStringList &preferences);
    qsizetype lyricsProviderIndex(const QString &id) const;
    bool isTvosStyle() const;
    bool isMobileStyle() const;
    QString lineScaleKey() const;
    QString lyricsToggleKey(const QString &name) const;
    void loadStyleLyricsSettings(bool emitSignals);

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
    bool m_desktopWallpaper = false;
    double m_loudnessGain = 0.25;
    bool m_animatedCovers = true;
    bool m_bleedArtwork = false;

    bool m_lineBlur = true;
    bool m_lineScale = false;
    bool m_lineFadeTransition = true;
    bool m_enhancedLineContrast = true;
    bool m_fadeCompletedLines = false;
    bool m_accelerateFill = true;
    int m_lyricsOffsetMs = 0;
    bool m_tapToSeek = true;
    bool m_swapPronunciation = false;
    bool m_animatePronunciation = false;
    bool m_compactPronunciation = true;
    bool m_pronounceLatinWords = true;
};
