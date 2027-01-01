#include "app/appsettings.h"
#include "lyrics/lyricsprovider.h"
#include "lyrics/profanity.h"

#include <QClipboard>
#include <QRegularExpression>
#include <QFontDatabase>
#include <QCoreApplication>
#include <QDebug>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaMethod>
#include <QMetaProperty>
#if QT_CONFIG(process)
#include <QProcess>
#endif
#include <QUrl>
#include <QUuid>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif

#include <algorithm>
#include <cmath>

namespace {

bool detectAndroidTv()
{
#ifdef Q_OS_ANDROID
    QJniObject ctx = QNativeInterface::QAndroidApplication::context();
    if (!ctx.isValid())
        return false;
    return QJniObject::callStaticMethod<jboolean>(
        "com/nurislamaibekuly/yourlyrics/ImmersiveHelper",
        "isAndroidTv",
        "(Landroid/content/Context;)Z",
        ctx.object());
#else
    return false;
#endif
}

double detectDisplayCornerRadius()
{
#ifdef Q_OS_ANDROID
    QJniObject ctx = QNativeInterface::QAndroidApplication::context();
    if (!ctx.isValid())
        return 0.0;
    const jfloat dp = QJniObject::callStaticMethod<jfloat>(
        "com/nurislamaibekuly/yourlyrics/ImmersiveHelper",
        "getDisplayCornerRadiusDp",
        "(Landroid/content/Context;)F",
        ctx.object());
    return (std::isfinite(dp) && dp > 0.0f) ? static_cast<double>(dp) : 0.0;
#else
    return 0.0;
#endif
}

QString defaultUiStyle()
{
#ifdef Q_OS_ANDROID
    return QStringLiteral("auto");
#else
    return QStringLiteral("macos");
#endif
}

QString normalizeUiStyle(const QString &value)
{
    static const QStringList kAllowed = {
        QStringLiteral("auto"),
        QStringLiteral("macos"),
        QStringLiteral("macos_old"),
        QStringLiteral("ios"),
        QStringLiteral("ipados"),
        QStringLiteral("tvos"),
    };
    return kAllowed.contains(value) ? value : defaultUiStyle();
}

constexpr QLatin1String kOwnFont("family:");

QString plainName(QString name, int length)
{
    name.removeIf([](QChar c) { return c == QLatin1Char('<') || c == QLatin1Char('>') || !c.isPrint(); });
    return name.trimmed().left(length);
}

QString normalizeFontFamily(const QString &value)
{
    static const QStringList kAllowed = {
        QStringLiteral("sf-pro"),
        QStringLiteral("system"),
        QStringLiteral("rounded"),
        QStringLiteral("serif"),
        QStringLiteral("mono"),
    };
    if (kAllowed.contains(value))
        return value;
    // One of the computer's own. It is kept even if it isn't installed here. Angle brackets
    // would be markup, and the name can come from someone else's look.
    if (value.startsWith(kOwnFont)) {
        const QString name = plainName(value.mid(kOwnFont.size()), 80);
        if (!name.isEmpty())
            return kOwnFont + name;
    }
    return QStringLiteral("sf-pro");
}

QStringList normalizeHiddenButtons(const QString &names)
{
    const QStringList asked = names.split(QLatin1Char(','));
    QStringList hidden;
    for (const char *known : {"star", "volume", "airplay", "queue"}) {
        if (asked.contains(QLatin1String(known)))
            hidden.append(QLatin1String(known));
    }
    return hidden;
}

int normalizeLyricsWeight(int weight)
{
    static constexpr int kWeights[] = {400, 500, 700, 800};
    int best = 700;
    int bestDist = 10000;
    for (int w : kWeights) {
        const int d = std::abs(w - weight);
        if (d < bestDist) {
            bestDist = d;
            best = w;
        }
    }
    return best;
}

QString normalizeAmbientScene(const QString &scene)
{
    return scene == QLatin1String("vinyl") || scene == QLatin1String("night") ? scene : QStringLiteral("drift");
}

QString normalizeFloatingStyle(const QString &style)
{
    return style == QLatin1String("light") || style == QLatin1String("cover") ? style : QStringLiteral("dark");
}

QString normalizeLyricsStyle(const QString &style)
{
    for (const char *known : {"macos", "macos15", "ios", "tvos"}) {
        if (style == QLatin1String(known))
            return style;
    }
    return QStringLiteral("auto");
}

// What a look holds. The layout and the lyrics style come first, because they decide
// which of the other settings are in use.
constexpr const char *kLookSettings[] = {
    "uiStyle", "lyricsStyle", "uiTheme", "liquidGlass", "glassAppearance",
    "fontFamily", "lyricsWeight", "lyricsTextCase", "lyricsFontVh", "lyricsSpacing",
    "backdropPulse", "animatedCovers", "bleedArtwork", "wideArtwork",
    "lineBlur", "lineScale", "lineFadeTransition", "enhancedLineContrast",
    "fadeCompletedLines", "lineByLine", "accelerateFill",
    "hiddenButtons",
};

// A shared look is its name and its settings by position, in this order. Add new ones at the
// end and never move one, or codes people have posted stop working.
constexpr const char *kLookCode[] = {
    "uiStyle", "lyricsStyle", "uiTheme", "liquidGlass", "glassAppearance",
    "fontFamily", "lyricsWeight", "lyricsTextCase", "lyricsFontVh", "lyricsSpacing",
    "backdropPulse", "animatedCovers", "bleedArtwork", "wideArtwork",
    "lineBlur", "lineScale", "lineFadeTransition", "enhancedLineContrast",
    "fadeCompletedLines", "lineByLine", "accelerateFill",
    "hiddenButtons",
};
static_assert(std::size(kLookCode) == std::size(kLookSettings));
constexpr QLatin1String kLookCodeStart("yourlyrics:look:");

bool sameSetting(const QVariant &a, const QVariant &b)
{
    if (a.typeId() == QMetaType::Double || b.typeId() == QMetaType::Double)
        return std::abs(a.toDouble() - b.toDouble()) < 0.0001;
    return a.toString() == b.toString();
}

QString normalizeTextCase(const QString &value)
{
    if (value == QLatin1String("uppercase") || value == QLatin1String("lowercase"))
        return value;
    return QStringLiteral("original");
}

} // namespace

AppSettings::AppSettings(QObject *parent)
    : QObject(parent)
    , m_lyricsProviderPreferences(LyricsProvider::normalizeSourcePreferences(
          m_settings.value(QString::fromLatin1(LyricsProvider::preferencesKey)).toStringList()))
    , m_isAndroidTv(detectAndroidTv())
    , m_displayCornerRadius(detectDisplayCornerRadius())
    , m_uiStyle(normalizeUiStyle(m_settings.value(QStringLiteral("appearance/uiStyle"), defaultUiStyle()).toString()))
    , m_uiScale(std::clamp(m_settings.value(QStringLiteral("ui/scale"), 1.0).toDouble(), 0.75, 2.0))
    , m_uiTheme(m_settings.value(QStringLiteral("appearance/uiTheme"), QStringLiteral("dark")).toString())
    , m_liquidGlass(m_settings.value(QStringLiteral("appearance/liquidGlass"), true).toBool())
    , m_helloSeen(m_settings.value(QStringLiteral("app/helloSeen"), false).toBool())
    , m_glassAppearance(std::round(std::clamp(m_settings.value(QStringLiteral("appearance/glassAppearance"), 0.5).toDouble(), 0.0, 1.0) * 20.0) * 0.05)
    , m_fontFamily(normalizeFontFamily(m_settings.value(QStringLiteral("typography/fontFamily"), QStringLiteral("sf-pro")).toString()))
    , m_lyricsWeight(normalizeLyricsWeight(m_settings.value(QStringLiteral("typography/lyricsWeight"), 700).toInt()))
    , m_lyricsTextCase(normalizeTextCase(m_settings.value(QStringLiteral("typography/lyricsTextCase"), QStringLiteral("original")).toString()))
    , m_lyricsFontVh(std::clamp(m_settings.value(QStringLiteral("typography/lyricsFontVh"), 5.0).toDouble(), 3.5, 8.0))
    , m_lyricsSpacing(std::clamp(m_settings.value(QStringLiteral("typography/lyricsSpacing"), 1.0).toDouble(), 0.5, 1.8))
    , m_pinned(m_settings.value(QStringLiteral("window/pinned"), false).toBool())
    , m_explicitFilter(m_settings.value(QStringLiteral("lyrics/explicitFilter"), false).toBool())
    , m_explicitBadge(m_settings.value(QStringLiteral("lyrics/explicitBadge"), true).toBool())
    , m_backdropPulse(m_settings.value(QStringLiteral("backdrop/pulse"), true).toBool())
    , m_floatingLyrics(m_settings.value(QStringLiteral("lyrics/floating"), false).toBool())
    , m_floatingStyle(normalizeFloatingStyle(m_settings.value(QStringLiteral("lyrics/floatingStyle")).toString()))
    , m_floatingSize(std::clamp(m_settings.value(QStringLiteral("lyrics/floatingSize"), 20.0).toDouble(), 14.0, 48.0))
    , m_desktopWallpaper(m_settings.value(QStringLiteral("backdrop/wallpaper"), false).toBool())
    , m_loudnessGain(std::clamp(m_settings.value(QStringLiteral("backdrop/loudnessGain"), 0.25).toDouble(), 0.0, 1.0))
    , m_animatedCovers(m_settings.value(QStringLiteral("artwork/animatedCovers"), true).toBool())
    , m_ambientScene(normalizeAmbientScene(m_settings.value(QStringLiteral("ambient/scene")).toString()))
    , m_ambientMinutes(std::clamp(m_settings.value(QStringLiteral("ambient/minutes"), 0).toInt(), 0, 60))
    , m_lineScale(m_settings.value(QStringLiteral("lyrics/lineScale"), false).toBool())
    , m_enhancedLineContrast(m_settings.value(QStringLiteral("lyrics/enhancedLineContrast"), true).toBool())
    , m_lineByLine(m_settings.value(QStringLiteral("lyrics/lineByLine"), false).toBool())
    , m_accelerateFill(m_settings.value(QStringLiteral("lyrics/accelerateFill"), true).toBool())
    , m_lyricsOffsetMs(std::clamp(m_settings.value(QStringLiteral("lyrics/offsetMs"), 0).toInt(), -2000, 2000))
    , m_tapToSeek(m_settings.value(QStringLiteral("lyrics/tapToSeek"), true).toBool())
    , m_swapPronunciation(m_settings.value(QStringLiteral("lyrics/swapPronunciation"), false).toBool())
    , m_animatePronunciation(m_settings.value(QStringLiteral("lyrics/animatePronunciation"), false).toBool())
    , m_compactPronunciation(m_settings.value(QStringLiteral("lyrics/compactPronunciation"), true).toBool())
    , m_pronounceLatinWords(m_settings.value(QStringLiteral("lyrics/pronounceLatinWords"), true).toBool())
    , m_hiddenButtons(normalizeHiddenButtons(m_settings.value(QStringLiteral("appearance/hiddenButtons")).toString()))
    , m_singButton(m_settings.value(QStringLiteral("lyrics/singButton"), true).toBool())
    , m_singVocalsOnly(m_settings.value(QStringLiteral("lyrics/singVocalsOnly"), false).toBool())
    , m_autoMix(m_settings.value(QStringLiteral("playback/autoMix"), false).toBool())
    , m_developerMode(m_settings.value(QStringLiteral("developer/enabled"), false).toBool())
    , m_backdropMesh(std::clamp(m_settings.value(QStringLiteral("developer/backdropMesh"), -1).toInt(), -1, 4))
    , m_backdropAlwaysWarp(m_settings.value(QStringLiteral("developer/backdropAlwaysWarp"), false).toBool())
    , m_backdropFlat(m_settings.value(QStringLiteral("developer/backdropFlat"), false).toBool())
    , m_showStats(m_settings.value(QStringLiteral("developer/showStats"), false).toBool())
{
    if (m_settings.contains(QStringLiteral("ui/scale"))
        && qFuzzyCompare(m_uiScale, 1.10)) {
        m_uiScale = 1.0;
        m_settings.setValue(QStringLiteral("ui/scale"), m_uiScale);
    }
    if (m_uiTheme != QStringLiteral("dark") && m_uiTheme != QStringLiteral("light"))
        m_uiTheme = QStringLiteral("dark");
    m_looks = QJsonDocument::fromJson(m_settings.value(QStringLiteral("looks/saved")).toByteArray()).array();
    loadLayoutSettings(false);
    loadStyleLyricsSettings(false);
    // Anything a look holds can make it the current one, or no longer that.
    const QMetaMethod changed = QMetaMethod::fromSignal(&AppSettings::currentLookChanged);
    for (const char *name : kLookSettings) {
        const QMetaProperty property = metaObject()->property(metaObject()->indexOfProperty(name));
        connect(this, property.notifySignal(), this, changed);
    }
    connect(this, &AppSettings::looksChanged, this, &AppSettings::currentLookChanged);
    qInfo() << "[settings] loaded style=" << m_uiStyle
            << "theme=" << m_uiTheme
            << "liquidGlass=" << m_liquidGlass
            << "font=" << m_fontFamily
            << "weight=" << m_lyricsWeight
            << "bleed=" << m_bleedArtwork
            << "blur=" << m_lineBlur;
}

bool AppSettings::isTvosStyle() const
{
    return m_uiStyle == QLatin1String("tvos")
        || (m_uiStyle == QLatin1String("auto") && m_isAndroidTv);
}

bool AppSettings::isMobileStyle() const
{
    const QString &style = m_effectiveUiStyle.isEmpty() ? m_uiStyle : m_effectiveUiStyle;
    return style == QLatin1String("ios")
        || style == QLatin1String("phone_landscape")
        || style == QLatin1String("ipados");
}

void AppSettings::setEffectiveUiStyle(const QString &style)
{
    if (m_effectiveUiStyle == style)
        return;
    const bool wasMobile = isMobileStyle();
    const bool wasIosLyrics = iosLyrics();
    const bool wasTvLyrics = tvLyrics();
    const bool wasOldMacLyrics = oldMacLyrics();
    const QString wasStyle = lyricsStyle();
    m_effectiveUiStyle = style;
    loadLayoutSettings(true);
    if (wasMobile != isMobileStyle() || wasOldMacLyrics != oldMacLyrics())
        loadStyleLyricsSettings(true);
    if (wasIosLyrics != iosLyrics() || wasTvLyrics != tvLyrics()
        || wasOldMacLyrics != oldMacLyrics() || wasStyle != lyricsStyle())
        emit lyricsStyleChanged();
}

QString AppSettings::layoutKey(const QString &name) const
{
    QString layout = m_uiStyle;
    if (layout == QLatin1String("auto")) {
        layout = !m_effectiveUiStyle.isEmpty() ? m_effectiveUiStyle
            : m_isAndroidTv ? QStringLiteral("tvos") : QStringLiteral("macos");
    }
    if (layout == QLatin1String("phone_landscape"))
        layout = QStringLiteral("ios");
    return QStringLiteral("layouts/") + layout + QLatin1Char('/') + name;
}

// The lyrics style is announced by the callers, which compare what it comes down to.
void AppSettings::loadLayoutSettings(bool emitSignals)
{
    // Until a layout has its own, it uses what was chosen before layouts remembered theirs.
    const auto own = [this](const QString &name, const QString &sharedKey, const QVariant &otherwise) {
        return m_settings.value(layoutKey(name), m_settings.value(sharedKey, otherwise));
    };
    const bool bleed = own(QStringLiteral("bleedArtwork"), QStringLiteral("artwork/bleedArtwork"), true).toBool();
    const bool wide = own(QStringLiteral("wideArtwork"), QStringLiteral("artwork/wideArtwork"), true).toBool();
    const bool tvos = layoutKey(QString()) == QLatin1String("layouts/tvos/");
    m_lyricsStyle = normalizeLyricsStyle(tvos
        ? m_settings.value(layoutKey(QStringLiteral("lyricsStyle")), QStringLiteral("tvos")).toString()
        : own(QStringLiteral("lyricsStyle"), QStringLiteral("lyrics/style"), QStringLiteral("auto")).toString());

    const bool bleedChanged = m_bleedArtwork != bleed;
    const bool wideChanged = m_wideArtwork != wide;
    m_bleedArtwork = bleed;
    m_wideArtwork = wide;
    if (!emitSignals)
        return;
    if (bleedChanged) emit bleedArtworkChanged();
    if (wideChanged) emit wideArtworkChanged();
}

QString AppSettings::lineScaleKey() const
{
    if (oldMacLyrics())
        return QStringLiteral("lyrics/macos15/lineScale");
    return isMobileStyle()
        ? QStringLiteral("lyrics/mobile/lineScale")
        : QStringLiteral("lyrics/lineScale");
}

QString AppSettings::contrastKey() const
{
    return oldMacLyrics()
        ? QStringLiteral("lyrics/macos15/enhancedLineContrast")
        : QStringLiteral("lyrics/enhancedLineContrast");
}

QString AppSettings::lyricsToggleKey(const QString &name) const
{
    if (oldMacLyrics())
        return QStringLiteral("lyrics/macos15/") + name;
    return isTvosStyle()
        ? (QStringLiteral("lyrics/tvos/") + name)
        : (QStringLiteral("lyrics/") + name);
}

void AppSettings::loadStyleLyricsSettings(bool emitSignals)
{
    // Music on macOS 15 has sharp lines and hides the sung ones. These are only where the
    // switches start: each can be changed, and the other styles keep their own.
    const bool oldMac = oldMacLyrics();
    const bool tvos = !oldMac && isTvosStyle();
    const bool nextBlur = m_settings.value(lyricsToggleKey(QStringLiteral("lineBlur")), !tvos && !oldMac).toBool();
    const bool nextFade = m_settings.value(lyricsToggleKey(QStringLiteral("lineFadeTransition")), true).toBool();
    const bool nextFadeCompleted = m_settings.value(lyricsToggleKey(QStringLiteral("fadeCompletedLines")), tvos || oldMac).toBool();
    const bool nextContrast = m_settings.value(contrastKey(), !oldMac).toBool();
    // iOS and iPadOS styles keep their own line scale choice, on by default
    const bool nextLineScale = m_settings.value(lineScaleKey(), !oldMac && isMobileStyle()).toBool();

    const bool blurChanged = (m_lineBlur != nextBlur);
    const bool fadeChanged = (m_lineFadeTransition != nextFade);
    const bool fadeCompletedChanged = (m_fadeCompletedLines != nextFadeCompleted);
    const bool scaleChanged = (m_lineScale != nextLineScale);
    const bool contrastChanged = (m_enhancedLineContrast != nextContrast);

    m_lineBlur = nextBlur;
    m_lineFadeTransition = nextFade;
    m_fadeCompletedLines = nextFadeCompleted;
    m_lineScale = nextLineScale;
    m_enhancedLineContrast = nextContrast;

    if (!emitSignals)
        return;
    if (blurChanged) emit lineBlurChanged();
    if (fadeChanged) emit lineFadeTransitionChanged();
    if (fadeCompletedChanged) emit fadeCompletedLinesChanged();
    if (scaleChanged) emit lineScaleChanged();
    if (contrastChanged) emit enhancedLineContrastChanged();
}

void AppSettings::setUiTheme(const QString &theme)
{
    const QString normalized = (theme == QStringLiteral("light"))
        ? QStringLiteral("light")
        : QStringLiteral("dark");
    if (m_uiTheme == normalized)
        return;
    m_uiTheme = normalized;
    m_settings.setValue(QStringLiteral("appearance/uiTheme"), m_uiTheme);
    emit uiThemeChanged();
}

void AppSettings::setUiStyle(const QString &style)
{
    const QString normalized = normalizeUiStyle(style);
    if (m_uiStyle == normalized)
        return;
    m_uiStyle = normalized;
    m_settings.setValue(QStringLiteral("appearance/uiStyle"), m_uiStyle);
    const QString wasLyrics = m_lyricsStyle;
    loadLayoutSettings(true);
    loadStyleLyricsSettings(true);
    if (wasLyrics != m_lyricsStyle)
        emit lyricsStyleChanged();
    emit uiStyleChanged();
}

void AppSettings::setLiquidGlass(bool enabled)
{
    if (m_liquidGlass == enabled)
        return;
    m_liquidGlass = enabled;
    m_settings.setValue(QStringLiteral("appearance/liquidGlass"), m_liquidGlass);
    emit liquidGlassChanged();
}

void AppSettings::setHelloSeen(bool seen)
{
    if (m_helloSeen == seen)
        return;
    m_helloSeen = seen;
    m_settings.setValue(QStringLiteral("app/helloSeen"), m_helloSeen);
    emit helloSeenChanged();
}

void AppSettings::setGlassAppearance(double value)
{
    const double clamped = std::clamp(std::isfinite(value) ? value : 0.5, 0.0, 1.0);
    const double quantized = std::round(clamped * 20.0) * 0.05;
    if (qFuzzyCompare(m_glassAppearance + 1.0, quantized + 1.0))
        return;
    m_glassAppearance = quantized;
    m_settings.setValue(QStringLiteral("appearance/glassAppearance"), m_glassAppearance);
    emit glassAppearanceChanged();
}

void AppSettings::setFontFamily(const QString &family)
{
    const QString normalized = normalizeFontFamily(family);
    if (m_fontFamily == normalized)
        return;
    m_fontFamily = normalized;
    m_settings.setValue(QStringLiteral("typography/fontFamily"), m_fontFamily);
    emit fontFamilyChanged();
}

void AppSettings::setLyricsWeight(int weight)
{
    const int normalized = normalizeLyricsWeight(weight);
    if (m_lyricsWeight == normalized)
        return;
    m_lyricsWeight = normalized;
    m_settings.setValue(QStringLiteral("typography/lyricsWeight"), m_lyricsWeight);
    emit lyricsWeightChanged();
}

void AppSettings::setLyricsTextCase(const QString &textCase)
{
    const QString normalized = normalizeTextCase(textCase);
    if (m_lyricsTextCase == normalized)
        return;
    m_lyricsTextCase = normalized;
    m_settings.setValue(QStringLiteral("typography/lyricsTextCase"), m_lyricsTextCase);
    emit lyricsTextCaseChanged();
}

void AppSettings::setLyricsFontVh(double vh)
{
    const double clamped = std::clamp(std::isfinite(vh) ? vh : 5.0, 3.5, 8.0);
    if (qFuzzyCompare(m_lyricsFontVh, clamped))
        return;
    m_lyricsFontVh = clamped;
    m_settings.setValue(QStringLiteral("typography/lyricsFontVh"), m_lyricsFontVh);
    emit lyricsFontVhChanged();
}

void AppSettings::setLyricsSpacing(double spacing)
{
    const double clamped = std::clamp(std::isfinite(spacing) ? spacing : 1.0, 0.5, 1.8);
    if (qFuzzyCompare(m_lyricsSpacing, clamped))
        return;
    m_lyricsSpacing = clamped;
    m_settings.setValue(QStringLiteral("typography/lyricsSpacing"), m_lyricsSpacing);
    emit lyricsSpacingChanged();
}

void AppSettings::setExplicitFilter(bool enabled)
{
    if (m_explicitFilter == enabled)
        return;
    m_explicitFilter = enabled;
    m_settings.setValue(QStringLiteral("lyrics/explicitFilter"), m_explicitFilter);
    emit explicitFilterChanged();
}

void AppSettings::setExplicitBadge(bool enabled)
{
    if (m_explicitBadge == enabled)
        return;
    m_explicitBadge = enabled;
    m_settings.setValue(QStringLiteral("lyrics/explicitBadge"), m_explicitBadge);
    emit explicitBadgeChanged();
}

void AppSettings::setHiddenButtons(const QString &names)
{
    const QStringList hidden = normalizeHiddenButtons(names);
    if (m_hiddenButtons == hidden)
        return;
    m_hiddenButtons = hidden;
    m_settings.setValue(QStringLiteral("appearance/hiddenButtons"), hiddenButtons());
    emit hiddenButtonsChanged();
}

void AppSettings::showButton(const QString &name, bool shown)
{
    QStringList hidden = m_hiddenButtons;
    hidden.removeAll(name);
    if (!shown)
        hidden.append(name);
    setHiddenButtons(hidden.join(QLatin1Char(',')));
}

void AppSettings::setSingButton(bool enabled)
{
    if (m_singButton == enabled)
        return;
    m_singButton = enabled;
    m_settings.setValue(QStringLiteral("lyrics/singButton"), m_singButton);
    emit singButtonChanged();
}

void AppSettings::setAutoMix(bool enabled)
{
    if (m_autoMix == enabled)
        return;
    m_autoMix = enabled;
    m_settings.setValue(QStringLiteral("playback/autoMix"), m_autoMix);
    emit autoMixChanged();
}

void AppSettings::setSingVocalsOnly(bool enabled)
{
    if (m_singVocalsOnly == enabled)
        return;
    m_singVocalsOnly = enabled;
    m_settings.setValue(QStringLiteral("lyrics/singVocalsOnly"), m_singVocalsOnly);
    emit singVocalsOnlyChanged();
}

void AppSettings::setLyricsStyle(const QString &style)
{
    const QString value = normalizeLyricsStyle(style);
    if (m_lyricsStyle == value)
        return;
    const bool wasOldMacLyrics = oldMacLyrics();
    m_lyricsStyle = value;
    m_settings.setValue(layoutKey(QStringLiteral("lyricsStyle")), m_lyricsStyle);
    if (wasOldMacLyrics != oldMacLyrics())
        loadStyleLyricsSettings(true);
    emit lyricsStyleChanged();
}

void AppSettings::copyToClipboard(const QString &text) const
{
    if (QClipboard *clipboard = QGuiApplication::clipboard())
        clipboard->setText(text);
}

QString AppSettings::clipboardText() const
{
    const QClipboard *clipboard = QGuiApplication::clipboard();
    return clipboard ? clipboard->text() : QString();
}

QStringList AppSettings::installedFonts() const
{
    static const QStringList fonts = [] {
        QStringList list;
        for (const QString &family : QFontDatabase::families(QFontDatabase::Latin)) {
            if (!family.startsWith(QLatin1Char('.')) && !family.startsWith(QLatin1Char('@'))
                && !QFontDatabase::isPrivateFamily(family) && plainName(family, 80) == family)
                list.append(family);
        }
        return list;
    }();
    return fonts;
}

bool AppSettings::hasFont(const QString &name) const
{
    return QFontDatabase::hasFamily(name);
}

void AppSettings::setDeveloperMode(bool enabled)
{
    if (m_developerMode == enabled)
        return;
    m_developerMode = enabled;
    m_settings.setValue(QStringLiteral("developer/enabled"), m_developerMode);
    emit developerModeChanged();
}

void AppSettings::setBackdropMesh(int mesh)
{
    mesh = std::clamp(mesh, -1, 4);
    if (m_backdropMesh == mesh)
        return;
    m_backdropMesh = mesh;
    m_settings.setValue(QStringLiteral("developer/backdropMesh"), m_backdropMesh);
    emit backdropMeshChanged();
}

void AppSettings::setBackdropAlwaysWarp(bool enabled)
{
    if (m_backdropAlwaysWarp == enabled)
        return;
    m_backdropAlwaysWarp = enabled;
    m_settings.setValue(QStringLiteral("developer/backdropAlwaysWarp"), m_backdropAlwaysWarp);
    emit backdropAlwaysWarpChanged();
}

void AppSettings::setBackdropFlat(bool enabled)
{
    if (m_backdropFlat == enabled)
        return;
    m_backdropFlat = enabled;
    m_settings.setValue(QStringLiteral("developer/backdropFlat"), m_backdropFlat);
    emit backdropFlatChanged();
}

void AppSettings::setShowStats(bool enabled)
{
    if (m_showStats == enabled)
        return;
    m_showStats = enabled;
    m_settings.setValue(QStringLiteral("developer/showStats"), m_showStats);
    emit showStatsChanged();
}

void AppSettings::resetDeveloperOptions()
{
    setBackdropMesh(-1);
    setBackdropAlwaysWarp(false);
    setBackdropFlat(false);
    setShowStats(false);
}

bool AppSettings::hasProfanity(const QString &text) const
{
    return profanityPattern().match(text).hasMatch();
}

void AppSettings::setPinned(bool enabled)
{
    if (m_pinned == enabled)
        return;
    m_pinned = enabled;
    m_settings.setValue(QStringLiteral("window/pinned"), m_pinned);
    emit pinnedChanged();
}

void AppSettings::setFloatingLyrics(bool enabled)
{
    if (m_floatingLyrics == enabled)
        return;
    m_floatingLyrics = enabled;
    m_settings.setValue(QStringLiteral("lyrics/floating"), m_floatingLyrics);
    emit floatingLyricsChanged();
}

void AppSettings::setFloatingStyle(const QString &style)
{
    const QString next = normalizeFloatingStyle(style);
    if (m_floatingStyle == next)
        return;
    m_floatingStyle = next;
    m_settings.setValue(QStringLiteral("lyrics/floatingStyle"), m_floatingStyle);
    emit floatingStyleChanged();
}

void AppSettings::setFloatingSize(double size)
{
    size = std::isfinite(size) ? std::clamp(size, 14.0, 48.0) : 20.0;
    if (std::abs(m_floatingSize - size) < 0.001)
        return;
    m_floatingSize = size;
    m_settings.setValue(QStringLiteral("lyrics/floatingSize"), m_floatingSize);
    emit floatingSizeChanged();
}

void AppSettings::setDesktopWallpaper(bool enabled)
{
    if (m_desktopWallpaper == enabled)
        return;
    m_desktopWallpaper = enabled;
    m_settings.setValue(QStringLiteral("backdrop/wallpaper"), m_desktopWallpaper);
    emit desktopWallpaperChanged();
}

void AppSettings::setBackdropPulse(bool enabled)
{
    if (m_backdropPulse == enabled)
        return;
    m_backdropPulse = enabled;
    m_settings.setValue(QStringLiteral("backdrop/pulse"), m_backdropPulse);
    emit backdropPulseChanged();
}

void AppSettings::setUiScale(double scale)
{
    const double clamped = std::clamp(std::isfinite(scale) ? scale : 1.0, 0.75, 2.0);
    if (qFuzzyCompare(m_uiScale, clamped))
        return;
    m_uiScale = clamped;
    m_settings.setValue(QStringLiteral("ui/scale"), m_uiScale);
    emit uiScaleChanged();
}

void AppSettings::setLoudnessGain(double gain)
{
    const double clamped = std::clamp(std::isfinite(gain) ? gain : 0.25, 0.0, 1.0);
    if (qFuzzyCompare(m_loudnessGain + 1.0, clamped + 1.0))
        return;
    m_loudnessGain = clamped;
    m_settings.setValue(QStringLiteral("backdrop/loudnessGain"), m_loudnessGain);
    emit loudnessGainChanged();
}

void AppSettings::setAnimatedCovers(bool enabled)
{
    if (m_animatedCovers == enabled)
        return;
    m_animatedCovers = enabled;
    m_settings.setValue(QStringLiteral("artwork/animatedCovers"), m_animatedCovers);
    emit animatedCoversChanged();
}

void AppSettings::setAmbientScene(const QString &scene)
{
    const QString next = normalizeAmbientScene(scene);
    if (m_ambientScene == next)
        return;
    m_ambientScene = next;
    m_settings.setValue(QStringLiteral("ambient/scene"), m_ambientScene);
    emit ambientSceneChanged();
}

void AppSettings::setAmbientMinutes(int minutes)
{
    minutes = std::clamp(minutes, 0, 60);
    if (m_ambientMinutes == minutes)
        return;
    m_ambientMinutes = minutes;
    m_settings.setValue(QStringLiteral("ambient/minutes"), m_ambientMinutes);
    emit ambientMinutesChanged();
}

void AppSettings::setWideArtwork(bool enabled)
{
    if (m_wideArtwork == enabled)
        return;
    m_wideArtwork = enabled;
    m_settings.setValue(layoutKey(QStringLiteral("wideArtwork")), m_wideArtwork);
    emit wideArtworkChanged();
}

void AppSettings::setBleedArtwork(bool enabled)
{
    if (m_bleedArtwork == enabled)
        return;
    m_bleedArtwork = enabled;
    m_settings.setValue(layoutKey(QStringLiteral("bleedArtwork")), m_bleedArtwork);
    emit bleedArtworkChanged();
}

void AppSettings::setLineBlur(bool enabled)
{
    if (m_lineBlur == enabled)
        return;
    m_lineBlur = enabled;
    m_settings.setValue(lyricsToggleKey(QStringLiteral("lineBlur")), m_lineBlur);
    emit lineBlurChanged();
}

void AppSettings::setLineScale(bool enabled)
{
    if (m_lineScale == enabled)
        return;
    m_lineScale = enabled;
    m_settings.setValue(lineScaleKey(), m_lineScale);
    emit lineScaleChanged();
}

void AppSettings::setLineFadeTransition(bool enabled)
{
    if (m_lineFadeTransition == enabled)
        return;
    m_lineFadeTransition = enabled;
    m_settings.setValue(lyricsToggleKey(QStringLiteral("lineFadeTransition")), m_lineFadeTransition);
    emit lineFadeTransitionChanged();
}

void AppSettings::setEnhancedLineContrast(bool enabled)
{
    if (m_enhancedLineContrast == enabled)
        return;
    m_enhancedLineContrast = enabled;
    m_settings.setValue(contrastKey(), m_enhancedLineContrast);
    emit enhancedLineContrastChanged();
}

void AppSettings::setFadeCompletedLines(bool enabled)
{
    if (m_fadeCompletedLines == enabled)
        return;
    m_fadeCompletedLines = enabled;
    m_settings.setValue(lyricsToggleKey(QStringLiteral("fadeCompletedLines")), m_fadeCompletedLines);
    emit fadeCompletedLinesChanged();
}

void AppSettings::setLineByLine(bool enabled)
{
    if (m_lineByLine == enabled)
        return;
    m_lineByLine = enabled;
    m_settings.setValue(QStringLiteral("lyrics/lineByLine"), m_lineByLine);
    emit lineByLineChanged();
}

void AppSettings::setAccelerateFill(bool enabled)
{
    if (m_accelerateFill == enabled)
        return;
    m_accelerateFill = enabled;
    m_settings.setValue(QStringLiteral("lyrics/accelerateFill"), m_accelerateFill);
    emit accelerateFillChanged();
}

void AppSettings::setLyricsOffsetMs(int ms)
{
    const int clamped = std::clamp(ms, -2000, 2000);
    if (m_lyricsOffsetMs == clamped)
        return;
    m_lyricsOffsetMs = clamped;
    m_settings.setValue(QStringLiteral("lyrics/offsetMs"), m_lyricsOffsetMs);
    emit lyricsOffsetMsChanged();
}

void AppSettings::setTapToSeek(bool enabled)
{
    if (m_tapToSeek == enabled)
        return;
    m_tapToSeek = enabled;
    m_settings.setValue(QStringLiteral("lyrics/tapToSeek"), m_tapToSeek);
    emit tapToSeekChanged();
}

void AppSettings::setSwapPronunciation(bool enabled)
{
    if (m_swapPronunciation == enabled)
        return;
    m_swapPronunciation = enabled;
    m_settings.setValue(QStringLiteral("lyrics/swapPronunciation"), m_swapPronunciation);
    emit swapPronunciationChanged();
}

void AppSettings::setAnimatePronunciation(bool enabled)
{
    if (m_animatePronunciation == enabled)
        return;
    m_animatePronunciation = enabled;
    m_settings.setValue(QStringLiteral("lyrics/animatePronunciation"), m_animatePronunciation);
    emit animatePronunciationChanged();
}

void AppSettings::setCompactPronunciation(bool enabled)
{
    if (m_compactPronunciation == enabled)
        return;
    m_compactPronunciation = enabled;
    m_settings.setValue(QStringLiteral("lyrics/compactPronunciation"), m_compactPronunciation);
    emit compactPronunciationChanged();
}

void AppSettings::setPronounceLatinWords(bool enabled)
{
    if (m_pronounceLatinWords == enabled)
        return;
    m_pronounceLatinWords = enabled;
    m_settings.setValue(QStringLiteral("lyrics/pronounceLatinWords"), m_pronounceLatinWords);
    emit pronounceLatinWordsChanged();
}

QVariantList AppSettings::lyricsProviders() const
{
    QVariantList result;
    const auto &sources = LyricsProvider::sources();
    for (const QString &preference : m_lyricsProviderPreferences) {
        const bool enabled = !preference.startsWith(QLatin1Char('!'));
        const QString id = enabled ? preference : preference.mid(1);
        const auto source = std::find_if(sources.cbegin(), sources.cend(),
                                         [&id](const auto &entry) { return entry.id == id; });
        result.append(QVariantMap{{QStringLiteral("id"), id},
                                  {QStringLiteral("label"), source->label},
                                  {QStringLiteral("enabled"), enabled}});
    }
    return result;
}

qsizetype AppSettings::lyricsProviderIndex(const QString &id) const
{
    if (id.startsWith(QLatin1Char('!')))
        return -1;
    const auto enabled = m_lyricsProviderPreferences.indexOf(id);
    return enabled >= 0 ? enabled : m_lyricsProviderPreferences.indexOf(QLatin1Char('!') + id);
}

void AppSettings::setLyricsProviderEnabled(const QString &id, bool enabled)
{
    const auto index = lyricsProviderIndex(id);
    if (index < 0)
        return;
    auto next = m_lyricsProviderPreferences;
    next[index] = enabled ? id : QLatin1Char('!') + id;
    saveLyricsProviders(next);
}

void AppSettings::moveLyricsProvider(const QString &id, int direction)
{
    if (direction != -1 && direction != 1)
        return;
    const auto index = lyricsProviderIndex(id);
    const auto target = index + direction;
    if (index < 0 || target < 0 || target >= m_lyricsProviderPreferences.size())
        return;
    auto next = m_lyricsProviderPreferences;
    next.swapItemsAt(index, target);
    saveLyricsProviders(next);
}

void AppSettings::resetLyricsProviders()
{
    saveLyricsProviders(LyricsProvider::normalizeSourcePreferences({}));
}

void AppSettings::saveLyricsProviders(const QStringList &preferences)
{
    if (preferences == m_lyricsProviderPreferences)
        return;
    m_lyricsProviderPreferences = preferences;
    m_settings.setValue(QString::fromLatin1(LyricsProvider::preferencesKey), preferences);
    emit lyricsProvidersChanged();
}

QVariantList AppSettings::looks() const
{
    QVariantList list;
    for (const QJsonValue &value : m_looks) {
        const QJsonObject look = value.toObject();
        list.append(QVariantMap{
            {QStringLiteral("id"), look.value(QStringLiteral("id")).toString()},
            {QStringLiteral("name"), look.value(QStringLiteral("name")).toString()},
            {QStringLiteral("uiStyle"), look.value(QStringLiteral("settings")).toObject().value(QStringLiteral("uiStyle")).toString()},
        });
    }
    return list;
}

QString AppSettings::currentLook() const
{
    for (const QJsonValue &value : m_looks) {
        const QJsonObject settings = value.toObject().value(QStringLiteral("settings")).toObject();
        const bool same = !settings.isEmpty() && std::all_of(std::begin(kLookSettings), std::end(kLookSettings), [&](const char *name) {
            const QJsonValue kept = settings.value(QLatin1String(name));
            return kept.isUndefined() || sameSetting(kept.toVariant(), property(name));
        });
        if (same)
            return value.toObject().value(QStringLiteral("id")).toString();
    }
    return {};
}

qsizetype AppSettings::lookIndex(const QString &id) const
{
    for (qsizetype i = 0; i < m_looks.size(); ++i) {
        if (m_looks.at(i).toObject().value(QStringLiteral("id")).toString() == id)
            return i;
    }
    return -1;
}

QString AppSettings::freeLookName(const QString &wanted, const QString &exceptId) const
{
    const QString base = wanted.trimmed().isEmpty() ? QStringLiteral("Look") : wanted.trimmed().left(40);
    const auto taken = [&](const QString &name) {
        return std::any_of(m_looks.begin(), m_looks.end(), [&](const QJsonValue &value) {
            const QJsonObject look = value.toObject();
            return look.value(QStringLiteral("id")).toString() != exceptId
                && look.value(QStringLiteral("name")).toString().compare(name, Qt::CaseInsensitive) == 0;
        });
    };
    QString name = base;
    for (int n = 2; taken(name); ++n)
        name = base + QLatin1Char(' ') + QString::number(n);
    return name;
}

QJsonObject AppSettings::lookNow() const
{
    QJsonObject settings;
    for (const char *name : kLookSettings)
        settings.insert(QLatin1String(name), QJsonValue::fromVariant(property(name)));
    return settings;
}

void AppSettings::storeLooks()
{
    m_settings.setValue(QStringLiteral("looks/saved"), QJsonDocument(m_looks).toJson(QJsonDocument::Compact));
    emit looksChanged();
}

QString AppSettings::saveLook(const QString &name)
{
    const QString id = QUuid::createUuid().toString(QUuid::Id128);
    m_looks.append(QJsonObject{
        {QStringLiteral("id"), id},
        {QStringLiteral("name"), freeLookName(name)},
        {QStringLiteral("settings"), lookNow()},
    });
    storeLooks();
    return id;
}

void AppSettings::applyLook(const QString &id)
{
    const qsizetype at = lookIndex(id);
    if (at < 0)
        return;
    const QJsonObject settings = m_looks.at(at).toObject().value(QStringLiteral("settings")).toObject();
    for (const char *name : kLookSettings) {
        const QJsonValue kept = settings.value(QLatin1String(name));
        if (!kept.isUndefined())
            setProperty(name, kept.toVariant());
    }
}

void AppSettings::updateLook(const QString &id)
{
    const qsizetype at = lookIndex(id);
    if (at < 0)
        return;
    QJsonObject look = m_looks.at(at).toObject();
    look.insert(QStringLiteral("settings"), lookNow());
    m_looks.replace(at, look);
    storeLooks();
}

void AppSettings::renameLook(const QString &id, const QString &name)
{
    const qsizetype at = lookIndex(id);
    if (at < 0 || name.trimmed().isEmpty())
        return;
    QJsonObject look = m_looks.at(at).toObject();
    look.insert(QStringLiteral("name"), freeLookName(name, id));
    m_looks.replace(at, look);
    storeLooks();
}

void AppSettings::removeLook(const QString &id)
{
    const qsizetype at = lookIndex(id);
    if (at < 0)
        return;
    m_looks.removeAt(at);
    storeLooks();
}

QString AppSettings::lookCode(const QString &id) const
{
    const qsizetype at = lookIndex(id);
    if (at < 0)
        return {};
    const QJsonObject look = m_looks.at(at).toObject();
    const QJsonObject settings = look.value(QStringLiteral("settings")).toObject();
    QJsonArray parts{look.value(QStringLiteral("name"))};
    for (const char *name : kLookCode) {
        const QJsonValue kept = settings.value(QLatin1String(name));
        if (kept.isBool())
            parts.append(kept.toBool() ? 1 : 0);
        else if (kept.isDouble())
            parts.append(std::round(kept.toDouble() * 10000) / 10000);
        else
            parts.append(kept.isUndefined() ? QJsonValue() : kept);
    }
    return kLookCodeStart + QString::fromLatin1(QJsonDocument(parts).toJson(QJsonDocument::Compact)
        .toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals));
}

QString AppSettings::addLookCode(const QString &text)
{
    static const QRegularExpression pattern(QStringLiteral("yourlyrics:look:([A-Za-z0-9_-]{20,4000})"));
    const QRegularExpressionMatch match = pattern.match(text);
    if (!match.hasMatch())
        return {};
    const QJsonArray parts = QJsonDocument::fromJson(
        QByteArray::fromBase64(match.captured(1).toLatin1(), QByteArray::Base64UrlEncoding)).array();
    if (parts.size() < 2 || !parts.at(0).isString() || !parts.at(1).isString())
        return {};
    QJsonObject settings;
    for (qsizetype i = 0; i < qsizetype(std::size(kLookCode)) && i + 1 < parts.size(); ++i) {
        const char *name = kLookCode[i];
        const QJsonValue part = parts.at(i + 1);
        if (!part.isString() && !part.isDouble())
            continue;
        // Kept the way this app would have saved it, and nothing it doesn't know.
        QVariant value = part.toVariant();
        const QMetaType type = metaObject()->property(metaObject()->indexOfProperty(name)).metaType();
        if (part.isString() != (type.id() == QMetaType::QString) || !value.convert(type))
            continue;
        const QByteArray key(name);
        if (key == "uiStyle")
            value = normalizeUiStyle(value.toString());
        else if (key == "fontFamily")
            value = normalizeFontFamily(value.toString());
        else if (key == "lyricsStyle")
            value = normalizeLyricsStyle(value.toString());
        else if (key == "lyricsTextCase")
            value = normalizeTextCase(value.toString());
        else if (key == "uiTheme")
            value = value.toString() == QLatin1String("light") ? QStringLiteral("light") : QStringLiteral("dark");
        else if (key == "hiddenButtons")
            value = normalizeHiddenButtons(value.toString()).join(QLatin1Char(','));
        else if (key == "lyricsWeight")
            value = normalizeLyricsWeight(std::clamp(value.toInt(), 100, 1000));
        else if (key == "glassAppearance")
            value = std::round(std::clamp(value.toDouble(), 0.0, 1.0) * 20.0) * 0.05;
        else if (key == "lyricsFontVh")
            value = std::clamp(value.toDouble(), 3.5, 8.0);
        else if (key == "lyricsSpacing")
            value = std::clamp(value.toDouble(), 0.5, 1.8);
        settings.insert(QLatin1String(name), QJsonValue::fromVariant(value));
    }
    if (settings.isEmpty())
        return {};
    // The same look again is still the one you have.
    for (const QJsonValue &value : std::as_const(m_looks)) {
        const QJsonObject mine = value.toObject().value(QStringLiteral("settings")).toObject();
        const bool same = std::all_of(std::begin(kLookSettings), std::end(kLookSettings), [&](const char *name) {
            const QJsonValue a = mine.value(QLatin1String(name)), b = settings.value(QLatin1String(name));
            return a.isUndefined() == b.isUndefined() && sameSetting(a.toVariant(), b.toVariant());
        });
        if (same)
            return value.toObject().value(QStringLiteral("id")).toString();
    }
    const QString id = QUuid::createUuid().toString(QUuid::Id128);
    m_looks.append(QJsonObject{
        {QStringLiteral("id"), id},
        {QStringLiteral("name"), freeLookName(plainName(parts.at(0).toString(), 40))},
        {QStringLiteral("settings"), settings},
    });
    storeLooks();
    return id;
}

QString AppSettings::missingFont(const QString &id) const
{
    const qsizetype at = lookIndex(id);
    const QString font = at < 0 ? QString() : m_looks.at(at).toObject().value(QStringLiteral("settings"))
        .toObject().value(QStringLiteral("fontFamily")).toString();
    return font.startsWith(kOwnFont) && !hasFont(font.mid(kOwnFont.size())) ? font.mid(kOwnFont.size()) : QString();
}

void AppSettings::resetDefaults()
{
    // Every layout goes back, not just the one on screen. Saved looks stay.
    for (const char *key : {"layouts", "artwork/bleedArtwork", "artwork/wideArtwork", "lyrics/style"})
        m_settings.remove(QLatin1String(key));
    setUiTheme(QStringLiteral("dark"));
    setUiStyle(defaultUiStyle());
    loadLayoutSettings(true);
    loadStyleLyricsSettings(true);
    emit lyricsStyleChanged();
    setUiScale(1.0);
    setLiquidGlass(true);
    setGlassAppearance(0.5);
    setFontFamily(QStringLiteral("sf-pro"));
    setLyricsWeight(700);
    setLyricsTextCase(QStringLiteral("original"));
    setHiddenButtons({});
    setSingButton(true);
    setSingVocalsOnly(false);
    setAutoMix(false);
    setLyricsFontVh(5.0);
    setLyricsSpacing(1.0);
    setPinned(false);
    setBackdropPulse(true);
    setFloatingLyrics(false);
    setFloatingStyle(QStringLiteral("dark"));
    setFloatingSize(20.0);
    setDesktopWallpaper(false);
    setLoudnessGain(0.25);
    setAnimatedCovers(true);
    setAmbientScene(QStringLiteral("drift"));
    setAmbientMinutes(0);
    m_settings.remove(QStringLiteral("lyrics/tvos/lineBlur"));
    m_settings.remove(QStringLiteral("lyrics/tvos/lineFadeTransition"));
    m_settings.remove(QStringLiteral("lyrics/tvos/fadeCompletedLines"));
    m_settings.remove(QStringLiteral("lyrics/tvos/accelerateFill"));
    for (const char *name : {"lineBlur", "lineScale", "lineFadeTransition", "enhancedLineContrast", "fadeCompletedLines"}) {
        m_settings.remove(QStringLiteral("lyrics/macos15/") + QLatin1String(name));
        m_settings.remove(QStringLiteral("lyrics/") + QLatin1String(name));
    }
    const bool oldMac = oldMacLyrics();
    setLineBlur(!oldMac);
    setLineScale(false);
    setLineFadeTransition(true);
    setEnhancedLineContrast(!oldMac);
    setFadeCompletedLines(oldMac);
    setLineByLine(false);
    setAccelerateFill(true);
    setLyricsOffsetMs(0);
    setTapToSeek(true);
    setSwapPronunciation(false);
    setAnimatePronunciation(false);
    setCompactPronunciation(true);
    setPronounceLatinWords(true);
    resetLyricsProviders();
    m_settings.sync();
    qInfo() << "[settings] reset to defaults";
}

void AppSettings::openCacheFolder()
{
    const QString path = LyricsProvider::cacheDirectory();
    QDir().mkpath(path);
    QDesktopServices::openUrl(QUrl::fromLocalFile(path));
}

int AppSettings::clearCache()
{
    const QString path = LyricsProvider::cacheDirectory();
    QDir dir(path);
    if (!dir.exists())
        return 0;
    int removed = 0;
    const QFileInfoList entries = dir.entryInfoList(QDir::Files | QDir::NoDotAndDotDot);
    for (const QFileInfo &fi : entries) {
        if (dir.remove(fi.fileName()))
            ++removed;
    }
    qInfo() << "[settings] cleared cache files:" << removed;
    return removed;
}

void AppSettings::refreshDisplayCornerRadius()
{
    const double next = detectDisplayCornerRadius();
    if (std::abs(next - m_displayCornerRadius) < 0.01)
        return;
    m_displayCornerRadius = next;
    emit displayCornerRadiusChanged();
}
