#include "lyricsprovider.h"
#include "lyricsparser.h"

#include <QSettings>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMetaObject>
#include <QMutexLocker>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QRegularExpression>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

#include <algorithm>
#include <cmath>
#include <limits>
#include <optional>

namespace {

constexpr const char *kLrcLibRoot = "https://lrclib.net/api/";
constexpr const char *kLyricsFlowRoot = "https://api.trylyricsflow.com";
constexpr const char *kBetterLyricsRoot = "https://api.betterlyrics.org";
constexpr const char *kUnisonRoot = "https://unison.betterlyrics.org";
constexpr const char *kPaxsenixRoot = "https://lyrics.paxsenix.org";
constexpr const char *kLrcRedRoot = "https://lrc.red";
constexpr const char *kLiriqoRoot = "https://api.liriqo-alfarrizi.my.id/v1";
constexpr const char *kAmllRoot = "https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main";
constexpr const char *kUserAgent = "yourLyrics (https://github.com/nurislamaibekuly/yourLyrics)";
// lrc.red asks every app to name itself with a link and a contact address.
constexpr const char *kLrcRedUserAgent = "yourLyrics (https://github.com/nurislamaibekuly/yourLyrics)";

constexpr int kRequestTimeoutMs = 7000;
constexpr double kMaxDurationDeltaSeconds = 5.0;
constexpr double kMaxLyricsFlowDurationDeltaSeconds = 8.0;
constexpr int kLyricsFlowSearchLimit = 50;
constexpr int kLyricsFlowArtistPageLimit = 6;
constexpr int kLyricsFlowAlbumPageLimit = 2;
constexpr int kLyricsFlowEditionArtistAttempts = 2;
constexpr int kLyricsFlowEditionAlbumAttempts = 2;
constexpr int kLyricsFlowEditionLyricsAttempts = 3;
constexpr int kLyricsFlowExplicitWordRank = 6;
constexpr double kMinLyricsFlowScore = 7.0;
constexpr qint64 kMaxLocalLyricsBytes = 4 * 1024 * 1024;
constexpr int kTrackDurationToleranceSeconds = 2;
constexpr int kLyricCacheVersion = 16;
constexpr qint64 kLyricCacheTtlMs = 30LL * 24 * 60 * 60 * 1000;

QString cleanText(const QString &value)
{
    return value.trimmed();
}

QString jsonString(const QJsonValue &v)
{
    if (v.isString())
        return v.toString().trimmed();
    if (v.isDouble())
        return QString::number(static_cast<qint64>(v.toDouble()));
    return QString();
}

bool jsonFiniteDouble(const QJsonValue &v, double &out)
{
    if (!v.isDouble())
        return false;
    const double d = v.toDouble();
    if (!std::isfinite(d))
        return false;
    out = d;
    return true;
}

QString trackIdentity(const LyricsProvider::TrackQuery &t)
{
    return t.title + QLatin1Char('\x1f') + t.artist + QLatin1Char('\x1f') + t.album;
}

QString trackKey(const LyricsProvider::TrackQuery &t)
{
    return trackIdentity(t) + QLatin1Char('\x1f')
        + QString::number(static_cast<qint64>(std::llround(std::max(0.0, t.durationSeconds))));
}

QString trackKeyIdentity(const QString &key)
{
    const int idx = key.lastIndexOf(QLatin1Char('\x1f'));
    return idx >= 0 ? key.left(idx) : key;
}

int trackKeyDuration(const QString &key)
{
    const int idx = key.lastIndexOf(QLatin1Char('\x1f'));
    if (idx < 0)
        return 0;
    return key.mid(idx + 1).toInt();
}

QString normalizeName(const QString &value)
{
    const QString decomposed = value.trimmed().normalized(QString::NormalizationForm_KD);
    QString stripped;
    stripped.reserve(decomposed.size());
    for (QChar ch : decomposed) {
        if (ch.category() != QChar::Mark_NonSpacing)
            stripped.append(ch);
    }
    QString out = stripped.toLower();
    out.replace(QLatin1Char('&'), QStringLiteral(" and "));
    static const QRegularExpression nonWordRe(QStringLiteral("[^\\p{L}\\p{N}]+"),
        QRegularExpression::UseUnicodePropertiesOption);
    out.replace(nonWordRe, QStringLiteral(" "));
    return out.trimmed();
}

QString coreTitle(const QString &value)
{
    static const QRegularExpression featRe(QStringLiteral("\\b(?:feat|ft|featuring)\\b.*$"));
    QString s = normalizeName(value);
    s.remove(featRe);
    return s.trimmed();
}

double matchTitle(const QString &candidate, const QString &query)
{
    const QString left = coreTitle(candidate);
    const QString right = coreTitle(query);
    if (left.isEmpty() || right.isEmpty())
        return 0.0;
    if (left == right)
        return 5.0;
    if (left.startsWith(right + QLatin1Char(' ')) || right.startsWith(left + QLatin1Char(' ')))
        return 3.0;
    if (left.contains(right) || right.contains(left))
        return 2.0;
    return 0.0;
}

QString alternateRecordingPhrase(const QString &value)
{
    static const QStringList phrases = {
        QStringLiteral("instrumental"),
        QStringLiteral("karaoke"),
        QStringLiteral("backing track"),
        QStringLiteral("off vocal"),
        QStringLiteral("cover"),
        QStringLiteral("tribute"),
        QStringLiteral("made famous by"),
        QStringLiteral("in the style of"),
        QStringLiteral("originally performed by"),
        QStringLiteral("remix"),
        QStringLiteral("bootleg"),
        QStringLiteral("mashup"),
        QStringLiteral("medley"),
        QStringLiteral("sped up"),
        QStringLiteral("slowed"),
        QStringLiteral("nightcore"),
        QStringLiteral("reverb"),
        QStringLiteral("8d"),
    };
    const QString text = QLatin1Char(' ') + normalizeName(value) + QLatin1Char(' ');
    for (const QString &phrase : phrases) {
        if (text.contains(QLatin1Char(' ') + phrase + QLatin1Char(' ')))
            return phrase;
    }
    return QString();
}

QSet<QString> artistParts(const QString &value)
{
    static const QRegularExpression splitRe(
        QStringLiteral("\\s*[,&+/]\\s*|\\s+(?:and|with|feat\\.?|ft\\.?|x)\\s+"),
        QRegularExpression::CaseInsensitiveOption);
    QSet<QString> parts;
    for (const QString &raw : value.trimmed().split(splitRe, Qt::SkipEmptyParts)) {
        const QString norm = normalizeName(raw);
        if (!norm.isEmpty())
            parts.insert(norm);
    }
    return parts;
}

double matchArtist(const QString &candidate, const QString &query)
{
    const QString left = normalizeName(candidate);
    const QString right = normalizeName(query);
    if (left.isEmpty() || right.isEmpty())
        return 0.0;
    if (left == right)
        return 3.0;
    if (left.contains(right) || right.contains(left))
        return 1.5;

    const QSet<QString> leftParts = artistParts(candidate);
    const QSet<QString> rightParts = artistParts(query);
    int shared = 0;
    for (const QString &part : rightParts) {
        if (leftParts.contains(part))
            ++shared;
    }
    if (shared == 0)
        return 0.0;
    return (shared == leftParts.size() && shared == rightParts.size()) ? 2.5 : 1.5;
}

bool containsEither(const QString &candidate, const QString &query)
{
    if (candidate.isEmpty() || query.isEmpty())
        return false;
    const QString left = candidate.toLower();
    const QString right = query.toLower();
    return left.contains(right) || right.contains(left);
}

QString albumBaseName(const QString &value)
{
    static const QRegularExpression parenRe(QStringLiteral("\\([^)]*\\)"));
    static const QRegularExpression bracketRe(QStringLiteral("\\[[^\\]]*\\]"));
    QString s = value.trimmed();
    s.replace(parenRe, QStringLiteral(" "));
    s.replace(bracketRe, QStringLiteral(" "));
    return normalizeName(s);
}

QString albumKey(const QString &value)
{
    const QString cleaned = value.trimmed().toLower();
    const QString base = albumBaseName(cleaned);
    if (!base.isEmpty())
        return base;
    static const QRegularExpression wsRe(QStringLiteral("\\s+"));
    QString collapsed = cleaned;
    collapsed.replace(wsRe, QStringLiteral(" "));
    return collapsed.trimmed();
}

int albumNameScore(const QString &candidate, const QString &query)
{
    const QString left = albumKey(candidate);
    const QString right = albumKey(query);
    if (left.isEmpty() || right.isEmpty())
        return 0;
    if (left == right)
        return 5;
    return (left.contains(right) || right.contains(left)) ? 2 : 0;
}

QStringList lyricsFlowStorefronts()
{
    QStringList out;
    const QString cc = QLocale::territoryToCode(QLocale::system().territory()).toLower();
    static const QRegularExpression twoLetter(QStringLiteral("^[a-z]{2}$"));
    if (twoLetter.match(cc).hasMatch())
        out.append(cc);
    if (!out.contains(QStringLiteral("us")))
        out.append(QStringLiteral("us"));
    return out;
}

QString albumIdFromUrl(const QString &value)
{
    static const QRegularExpression re(QStringLiteral("/(?:album|playlist)/[^/]+/(\\d+)(?:[?#]|$)"));
    const auto m = re.match(value.trimmed());
    return m.hasMatch() ? m.captured(1) : QString();
}

bool looksLikeTtml(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("<tt(?:\\s|>)"),
        QRegularExpression::CaseInsensitiveOption);
    return re.match(text).hasMatch();
}

bool looksLikeQrc(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("\\[\\d+,\\d+\\]"));
    return re.match(text).hasMatch();
}

bool looksLikeLrc(const QString &text)
{
    static const QRegularExpression re(QStringLiteral("\\[\\d+:\\d+"));
    return re.match(text).hasMatch();
}

QString escapeLyricXml(const QString &value)
{
    QString out;
    out.reserve(value.size() + 8);
    for (QChar ch : value) {
        switch (ch.unicode()) {
        case '&': out += QLatin1String("&amp;"); break;
        case '<': out += QLatin1String("&lt;"); break;
        case '>': out += QLatin1String("&gt;"); break;
        case '"': out += QLatin1String("&quot;"); break;
        case '\'': out += QLatin1String("&apos;"); break;
        default: out += ch; break;
        }
    }
    return out;
}

QString lyricCachePath(const QString &key)
{
    const QByteArray digest = QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha256).toHex();
    return LyricsProvider::cacheDirectory() + QLatin1Char('/') + QString::fromLatin1(digest) + QStringLiteral(".json");
}

struct PersistedHit {
    LyricsProvider::LyricsAsset value;
    bool fresh = false;
};

std::optional<PersistedHit> readPersistedLyrics(const QString &key)
{
    const QString path = lyricCachePath(key);
    QFileInfo info(path);
    if (!info.exists() || !info.isFile() || info.size() > kMaxLocalLyricsBytes)
        return std::nullopt;

    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return std::nullopt;

    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(file.readAll(), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return std::nullopt;

    const QJsonObject payload = doc.object();
    if (payload.value(QStringLiteral("version")).toInt(-1) != kLyricCacheVersion
        || payload.value(QStringLiteral("key")).toString() != key) {
        return std::nullopt;
    }

    const QJsonObject val = payload.value(QStringLiteral("value")).toObject();
    const QString text = val.value(QStringLiteral("text")).toString();
    if (text.isEmpty())
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = val.value(QStringLiteral("format")).toString();
    asset.source = val.value(QStringLiteral("source")).toString();
    asset.communityAuthor = cleanText(val.value(QStringLiteral("communityAuthor")).toString());
    asset.communityAuthorUrl = cleanText(val.value(QStringLiteral("communityAuthorUrl")).toString());
    asset.timed = true;

    const qint64 savedAt = static_cast<qint64>(payload.value(QStringLiteral("savedAt")).toDouble(-1.0));
    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    const bool fresh = (savedAt > 0) && ((nowMs - savedAt) < kLyricCacheTtlMs);
    return PersistedHit{std::move(asset), fresh};
}

void writePersistedLyrics(const QString &key, const LyricsProvider::LyricsAsset &asset)
{
    if (asset.text.isEmpty())
        return;

    const QString path = lyricCachePath(key);
    QDir().mkpath(QFileInfo(path).absolutePath());

    QJsonObject val;
    val.insert(QStringLiteral("text"), asset.text);
    val.insert(QStringLiteral("format"), asset.format);
    val.insert(QStringLiteral("source"), asset.source);
    val.insert(QStringLiteral("communityAuthor"), asset.communityAuthor);
    val.insert(QStringLiteral("communityAuthorUrl"), asset.communityAuthorUrl);

    QJsonObject payload;
    payload.insert(QStringLiteral("version"), kLyricCacheVersion);
    payload.insert(QStringLiteral("key"), key);
    payload.insert(QStringLiteral("savedAt"), static_cast<double>(QDateTime::currentMSecsSinceEpoch()));
    payload.insert(QStringLiteral("value"), val);

    const QString tmpPath = path + QStringLiteral(".%1.tmp").arg(QDateTime::currentMSecsSinceEpoch());
    QFile file(tmpPath);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    file.write(QJsonDocument(payload).toJson(QJsonDocument::Compact));
    file.close();
    QFile::remove(path);
    if (!QFile::rename(tmpPath, path))
        QFile::remove(tmpPath);
}

// Worker-thread HTTP helper with immediate cancellation and 4 MiB response cap.
const char *userAgentFor(const QUrl &url)
{
    return url.host() == QLatin1String("lrc.red") ? kLrcRedUserAgent : kUserAgent;
}

class WorkerHttp : public QObject
{
    Q_OBJECT

public:
    explicit WorkerHttp(std::shared_ptr<std::atomic<bool>> cancelled)
        : m_cancelled(std::move(cancelled))
    {
        m_nam.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    }

    struct Response {
        int status = 0;
        QByteArray body;
        bool ok() const { return status >= 200 && status < 300; }
    };

    struct JsonResponse {
        int status = 0;
        QJsonValue body;
    };

    bool isCancelled() const { return m_cancelled && m_cancelled->load(std::memory_order_acquire); }

    Response getRaw(const QUrl &url, const QByteArray &accept, qint64 maxBytes = kMaxLocalLyricsBytes)
    {
        Response res;
        if (isCancelled() || !url.isValid())
            return res;

#ifdef Q_OS_ANDROID
        // Qt on Android does not bundle OpenSSL by default, so route HTTPS/HTTP
        // requests through Android's native HttpURLConnection / BoringSSL stack.
        const QJniObject jUrl = QJniObject::fromString(url.toString(QUrl::FullyEncoded));
        const QJniObject jUa = QJniObject::fromString(QString::fromLatin1(userAgentFor(url)));
        const QJniObject jAccept = QJniObject::fromString(QString::fromLatin1(accept));
        const QJniObject arrObj = QJniObject::callStaticObjectMethod(
            "com/nurislamaibekuly/yourlyrics/HttpBridge",
            "get",
            "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;II)[B",
            jUrl.object<jstring>(),
            jUa.object<jstring>(),
            jAccept.object<jstring>(),
            static_cast<jint>(kRequestTimeoutMs),
            static_cast<jint>(std::min<qint64>(maxBytes, 16 * 1024 * 1024)));
        if (isCancelled() || !arrObj.isValid())
            return res;
        QJniEnvironment env;
        auto jbytes = arrObj.object<jbyteArray>();
        const jsize len = env->GetArrayLength(jbytes);
        if (len < 4)
            return res;
        QByteArray raw(len, Qt::Uninitialized);
        env->GetByteArrayRegion(jbytes, 0, len, reinterpret_cast<jbyte *>(raw.data()));
        const auto *u = reinterpret_cast<const unsigned char *>(raw.constData());
        res.status = (int(u[0]) << 24) | (int(u[1]) << 16) | (int(u[2]) << 8) | int(u[3]);
        if (len > 4)
            res.body = raw.mid(4);
        return res;
#endif

        QNetworkRequest req(url);
        req.setRawHeader("User-Agent", userAgentFor(url));
        req.setRawHeader("Accept", accept);
        req.setTransferTimeout(kRequestTimeoutMs);

        QNetworkReply *reply = m_nam.get(req);
        m_currentReply = reply;

        QEventLoop loop;
        m_currentLoop = &loop;
        bool overflow = false;

        QObject::connect(reply, &QNetworkReply::readyRead, &loop, [&]() {
            if (isCancelled()) {
                reply->abort();
                return;
            }
            if (maxBytes > 0 && (res.body.size() + reply->bytesAvailable()) > maxBytes) {
                overflow = true;
                reply->abort();
                return;
            }
            res.body.append(reply->readAll());
        });
        QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);

        // Guard in case cancellation happened right before entering loop.
        if (!isCancelled() && !reply->isFinished())
            loop.exec();

        m_currentLoop = nullptr;
        m_currentReply = nullptr;

        if (!overflow && !isCancelled()) {
            res.body.append(reply->readAll());
            if (maxBytes > 0 && res.body.size() > maxBytes) {
                overflow = true;
                res.body.clear();
            }
        } else {
            res.body.clear();
        }

        const QVariant statusAttr = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute);
        res.status = (statusAttr.isValid() && !overflow && !isCancelled()) ? statusAttr.toInt() : 0;
        if (reply->error() != QNetworkReply::NoError && res.status >= 200 && res.status < 300) {
            // Network/timeout/abort error overrides partial 2xx status.
            res.status = 0;
            res.body.clear();
        }
        reply->deleteLater();
        return res;
    }

    JsonResponse getJson(const QUrl &url)
    {
        const Response raw = getRaw(url, QByteArrayLiteral("application/json"));
        JsonResponse out;
        out.status = raw.status;
        if (!raw.ok() || raw.body.isEmpty())
            return out;
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(raw.body, &err);
        if (err.error != QJsonParseError::NoError)
            return out;
        if (doc.isObject())
            out.body = doc.object();
        else if (doc.isArray())
            out.body = doc.array();
        return out;
    }

public slots:
    void abortActive()
    {
        if (m_currentReply)
            m_currentReply->abort();
        if (m_currentLoop)
            m_currentLoop->quit();
    }

private:
    std::shared_ptr<std::atomic<bool>> m_cancelled;
    QNetworkAccessManager m_nam;
    QNetworkReply *m_currentReply = nullptr;
    QEventLoop *m_currentLoop = nullptr;
};

// --- LyricsFlow helpers ---

std::optional<LyricsProvider::LyricsFlowCandidate> lyricsFlowCandidateFrom(const QJsonValue &val)
{
    if (!val.isObject())
        return std::nullopt;
    const QJsonObject obj = val.toObject();
    const QJsonObject attrs = obj.value(QStringLiteral("attributes")).toObject();
    const QJsonObject artwork = attrs.value(QStringLiteral("artwork")).toObject();
    double durMs = 0.0;
    const bool hasDur = jsonFiniteDouble(attrs.value(QStringLiteral("durationInMillis")), durMs);

    LyricsProvider::LyricsFlowCandidate c;
    c.id = jsonString(obj.value(QStringLiteral("id")));
    c.albumId = albumIdFromUrl(attrs.value(QStringLiteral("url")).toString());
    c.title = cleanText(attrs.value(QStringLiteral("name")).toString());
    c.artist = cleanText(attrs.value(QStringLiteral("artistName")).toString());
    c.album = cleanText(attrs.value(QStringLiteral("albumName")).toString());
    c.rating = cleanText(attrs.value(QStringLiteral("contentRating")).toString());
    c.duration = hasDur ? durMs / 1000.0 : 0.0;
    c.synced = attrs.value(QStringLiteral("hasTimeSyncedLyrics")).toBool(false);
    c.artworkUrl = cleanText(artwork.value(QStringLiteral("url")).toString());
    return c;
}

std::optional<LyricsProvider::LyricsFlowResolved> scoreLyricsFlowCandidate(
    const std::optional<LyricsProvider::LyricsFlowCandidate> &candOpt,
    const LyricsProvider::TrackQuery &track)
{
    if (!candOpt.has_value() || candOpt->id.isEmpty())
        return std::nullopt;
    const auto &c = *candOpt;
    const double titleScore = matchTitle(c.title, track.title);
    if (titleScore < 2.0)
        return std::nullopt;
    const double artistScore = matchArtist(c.artist, track.artist);
    if (!track.artist.isEmpty() && artistScore == 0.0)
        return std::nullopt;
    if (!alternateRecordingPhrase(c.title).isEmpty()
        && alternateRecordingPhrase(track.title).isEmpty()) {
        return std::nullopt;
    }

    bool hasDurDelta = false;
    double durDelta = 0.0;
    if (track.durationSeconds > 0.0 && c.duration > 0.0) {
        hasDurDelta = true;
        durDelta = std::abs(c.duration - track.durationSeconds);
        if (durDelta > kMaxLyricsFlowDurationDeltaSeconds)
            return std::nullopt;
    }

    double score = titleScore + artistScore;
    if (hasDurDelta)
        score += std::max(0.0, 3.0 - durDelta / 3.0);
    if (matchTitle(c.album, track.album) > 0.0)
        score += 1.0;
    if (c.synced)
        score += 2.0;
    if (c.rating == QLatin1String("explicit"))
        score += 0.5;
    if (score < kMinLyricsFlowScore)
        return std::nullopt;

    LyricsProvider::LyricsFlowResolved r;
    r.candidate = c;
    r.score = score;
    r.hasDurationDelta = hasDurDelta;
    r.durationDelta = durDelta;
    return r;
}

void preferLyricsFlowCandidate(std::optional<LyricsProvider::LyricsFlowResolved> &best,
                               const std::optional<LyricsProvider::LyricsFlowResolved> &scored,
                               const QString &storefront)
{
    if (!scored.has_value())
        return;
    auto next = *scored;
    next.storefront = storefront;
    const double nextDelta = next.hasDurationDelta ? next.durationDelta : std::numeric_limits<double>::infinity();
    const double bestDelta = (best.has_value() && best->hasDurationDelta)
        ? best->durationDelta
        : std::numeric_limits<double>::infinity();
    if (!best.has_value()
        || next.score > best->score
        || (next.score == best->score && nextDelta < bestDelta)) {
        best = std::move(next);
    }
}

QJsonArray lyricsFlowSearchQuery(WorkerHttp &http, const QString &term, const QString &storefront)
{
    QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/search"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("term"), term);
    q.addQueryItem(QStringLiteral("types"), QStringLiteral("songs"));
    q.addQueryItem(QStringLiteral("storefront"), storefront);
    q.addQueryItem(QStringLiteral("limit"), QString::number(kLyricsFlowSearchLimit));
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return {};
    return res.body.toObject()
        .value(QStringLiteral("results")).toObject()
        .value(QStringLiteral("songs")).toObject()
        .value(QStringLiteral("data")).toArray();
}

QJsonArray lyricsFlowSearchSongs(WorkerHttp &http,
                                 const LyricsProvider::TrackQuery &track,
                                 const QString &storefront)
{
    QStringList parts;
    if (!track.title.isEmpty())
        parts.append(track.title);
    if (!track.artist.isEmpty())
        parts.append(track.artist);
    const QString term = parts.join(QLatin1Char(' '));
    if (term.isEmpty())
        return {};

    QJsonArray rows = lyricsFlowSearchQuery(http, term, storefront);
    if (rows.isEmpty() && !track.title.isEmpty() && !http.isCancelled()) {
        const QString titleOnly = track.title.trimmed();
        if (!titleOnly.isEmpty() && titleOnly.compare(term, Qt::CaseInsensitive) != 0)
            rows = lyricsFlowSearchQuery(http, titleOnly, storefront);
    }
    return rows;
}

QStringList lyricsFlowArtistIds(WorkerHttp &http,
                                const LyricsProvider::TrackQuery &track,
                                const QString &storefront)
{
    if (track.artist.isEmpty() || http.isCancelled())
        return {};

    QStringList terms;
    terms.append(track.artist);
    const QSet<QString> parts = artistParts(track.artist);
    if (parts.size() > 1) {
        for (const QString &p : parts)
            terms.append(p);
    }

    QHash<QString, int> matches;
    for (int i = 0; i < terms.size(); ++i) {
        if (http.isCancelled() || (i > 0 && !matches.isEmpty()))
            break;
        QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/search"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("term"), terms[i]);
        q.addQueryItem(QStringLiteral("types"), QStringLiteral("artists"));
        q.addQueryItem(QStringLiteral("storefront"), storefront);
        q.addQueryItem(QStringLiteral("limit"), QStringLiteral("10"));
        url.setQuery(q);

        const auto res = http.getJson(url);
        if (res.status != 200 || !res.body.isObject())
            continue;
        const QJsonArray rows = res.body.toObject()
            .value(QStringLiteral("results")).toObject()
            .value(QStringLiteral("artists")).toObject()
            .value(QStringLiteral("data")).toArray();
        for (const QJsonValue &v : rows) {
            const QJsonObject obj = v.toObject();
            const QString id = jsonString(obj.value(QStringLiteral("id")));
            const QString name = cleanText(obj.value(QStringLiteral("attributes")).toObject()
                                               .value(QStringLiteral("name")).toString());
            if (id.isEmpty() || name.isEmpty())
                continue;
            const int score = normalizeName(name) == normalizeName(track.artist)
                ? 2
                : (matchArtist(name, track.artist) > 0.0 ? 1 : 0);
            if (score > 0)
                matches.insert(id, std::max(matches.value(id, 0), score));
        }
    }

    QVector<std::pair<QString, int>> sorted;
    sorted.reserve(matches.size());
    for (auto it = matches.constBegin(); it != matches.constEnd(); ++it)
        sorted.push_back({it.key(), it.value()});
    std::sort(sorted.begin(), sorted.end(), [](const auto &a, const auto &b) {
        return a.second > b.second;
    });
    QStringList ids;
    ids.reserve(sorted.size());
    for (const auto &p : sorted)
        ids.append(p.first);
    return ids;
}

struct LyricsFlowAlbum {
    QString id;
    QString name;
    QString rating;
    QString storefront;
};

std::optional<LyricsFlowAlbum> lyricsFlowAlbumFrom(const QJsonValue &val)
{
    if (!val.isObject())
        return std::nullopt;
    const QJsonObject obj = val.toObject();
    const QString id = jsonString(obj.value(QStringLiteral("id")));
    if (id.isEmpty())
        return std::nullopt;
    const QJsonObject attrs = obj.value(QStringLiteral("attributes")).toObject();
    static const QRegularExpression sfRe(QStringLiteral("/v1/catalog/([a-z]{2})/"));
    const auto m = sfRe.match(cleanText(obj.value(QStringLiteral("href")).toString()));
    return LyricsFlowAlbum{
        id,
        cleanText(attrs.value(QStringLiteral("name")).toString()),
        cleanText(attrs.value(QStringLiteral("contentRating")).toString()),
        m.hasMatch() ? m.captured(1) : QStringLiteral("us"),
    };
}

QJsonArray lyricsFlowArtistAlbums(WorkerHttp &http, const QString &artistId)
{
    QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/artist/albums"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("artist"), artistId);
    url.setQuery(q);

    QJsonArray rows;
    for (int page = 0; page < kLyricsFlowAlbumPageLimit && url.isValid() && !http.isCancelled(); ++page) {
        const auto res = http.getJson(url);
        if (res.status != 200 || !res.body.isObject())
            break;
        const QJsonObject obj = res.body.toObject();
        for (const QJsonValue &item : obj.value(QStringLiteral("data")).toArray())
            rows.append(item);
        const QString next = cleanText(obj.value(QStringLiteral("next")).toString());
        url = next.isEmpty() ? QUrl() : QUrl(QString::fromLatin1(kLyricsFlowRoot)).resolved(QUrl(next));
    }
    return rows;
}

QJsonArray lyricsFlowAlbumTracks(WorkerHttp &http, const LyricsFlowAlbum &album)
{
    QUrl url(QString::fromLatin1(kLyricsFlowRoot)
             + QStringLiteral("/v1/catalog/%1/albums/%2").arg(album.storefront, album.id));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("l"), QStringLiteral("en-US"));
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return {};
    const QJsonArray data = res.body.toObject().value(QStringLiteral("data")).toArray();
    if (data.isEmpty())
        return {};
    return data.first().toObject()
        .value(QStringLiteral("relationships")).toObject()
        .value(QStringLiteral("tracks")).toObject()
        .value(QStringLiteral("data")).toArray();
}

std::optional<LyricsProvider::LyricsFlowResolved> lyricsFlowAlbumTrackCandidate(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track,
    const QString &artistId)
{
    if (track.album.isEmpty() || http.isCancelled())
        return std::nullopt;
    QVector<LyricsFlowAlbum> albums;
    for (const QJsonValue &v : lyricsFlowArtistAlbums(http, artistId)) {
        auto alb = lyricsFlowAlbumFrom(v);
        if (alb.has_value() && albumNameScore(alb->name, track.album) >= 2)
            albums.push_back(std::move(*alb));
    }
    if (albums.isEmpty())
        return std::nullopt;

    std::sort(albums.begin(), albums.end(), [&](const LyricsFlowAlbum &a, const LyricsFlowAlbum &b) {
        const int sa = albumNameScore(a.name, track.album);
        const int sb = albumNameScore(b.name, track.album);
        if (sa != sb)
            return sa > sb;
        return (a.rating == QLatin1String("explicit")) > (b.rating == QLatin1String("explicit"));
    });

    std::optional<LyricsProvider::LyricsFlowResolved> best;
    const int limit = std::min<int>(albums.size(), kLyricsFlowEditionAlbumAttempts);
    for (int i = 0; i < limit && !http.isCancelled(); ++i) {
        for (const QJsonValue &v : lyricsFlowAlbumTracks(http, albums[i])) {
            preferLyricsFlowCandidate(best, scoreLyricsFlowCandidate(lyricsFlowCandidateFrom(v), track),
                                      albums[i].storefront);
        }
    }
    return best;
}

std::optional<LyricsProvider::LyricsFlowResolved> lyricsFlowArtistSongs(
    WorkerHttp &http,
    const QString &artistId,
    const LyricsProvider::TrackQuery &track)
{
    QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/artist/songs"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("artist"), artistId);
    url.setQuery(q);

    std::optional<LyricsProvider::LyricsFlowResolved> best;
    for (int page = 0; page < kLyricsFlowArtistPageLimit && url.isValid() && !http.isCancelled(); ++page) {
        const auto res = http.getJson(url);
        if (res.status != 200 || !res.body.isObject())
            break;
        const QJsonObject obj = res.body.toObject();
        for (const QJsonValue &v : obj.value(QStringLiteral("data")).toArray()) {
            preferLyricsFlowCandidate(best, scoreLyricsFlowCandidate(lyricsFlowCandidateFrom(v), track),
                                      QStringLiteral("us"));
        }
        const QString next = cleanText(obj.value(QStringLiteral("next")).toString());
        url = next.isEmpty() ? QUrl() : QUrl(QString::fromLatin1(kLyricsFlowRoot)).resolved(QUrl(next));
    }
    return best;
}

std::optional<LyricsProvider::LyricsFlowResolved> resolveLyricsFlowTrackUncached(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    const QStringList storefronts = lyricsFlowStorefronts();
    std::optional<LyricsProvider::LyricsFlowResolved> best;

    for (const QString &sf : storefronts) {
        if (http.isCancelled())
            return std::nullopt;
        const QJsonArray rows = lyricsFlowSearchSongs(http, track, sf);
        for (const QJsonValue &v : rows) {
            preferLyricsFlowCandidate(best, scoreLyricsFlowCandidate(lyricsFlowCandidateFrom(v), track), sf);
        }
        if (best.has_value() && best->score >= 10.0)
            break;
    }
    if (best.has_value() || http.isCancelled())
        return best;

    const QString primarySf = storefronts.isEmpty() ? QStringLiteral("us") : storefronts.first();
    const QStringList artistIds = lyricsFlowArtistIds(http, track, primarySf);
    const int limit = std::min<int>(artistIds.size(), 5);
    for (int i = 0; i < limit && !http.isCancelled(); ++i) {
        auto fromAlbum = lyricsFlowAlbumTrackCandidate(http, track, artistIds[i]);
        if (fromAlbum.has_value())
            return fromAlbum;
        auto fromSongs = lyricsFlowArtistSongs(http, artistIds[i], track);
        if (fromSongs.has_value())
            return fromSongs;
    }
    return std::nullopt;
}

bool isWordLevelLyricsFlowLyrics(const QJsonObject &body, const QString &text)
{
    if (body.value(QStringLiteral("hasWordLevel")).toBool(false)
        || body.value(QStringLiteral("timingType")).toString() == QLatin1String("word")) {
        return true;
    }
    static const QRegularExpression re(QStringLiteral("itunes:timing=\"Word\""),
        QRegularExpression::CaseInsensitiveOption);
    return re.match(text).hasMatch() || text.contains(QLatin1String("<span"));
}

int lyricsFlowRank(const std::optional<LyricsProvider::LyricsAsset> &lyrics)
{
    if (!lyrics.has_value())
        return -10;
    if (!lyrics->timed) {
        if (lyrics->rating == QLatin1String("explicit"))
            return -1;
        return lyrics->rating == QLatin1String("clean") ? -3 : -2;
    }
    if (lyrics->rating == QLatin1String("explicit"))
        return lyrics->wordLevel ? 6 : 5;
    if (lyrics->wordLevel)
        return lyrics->rating == QLatin1String("clean") ? 2 : 3;
    return lyrics->rating == QLatin1String("clean") ? 0 : 1;
}

std::optional<LyricsProvider::LyricsAsset> fetchLyricsFlowCommunityLyrics(
    WorkerHttp &http,
    const QString &songId)
{
    if (songId.isEmpty() || http.isCancelled())
        return std::nullopt;
    const QUrl url(QString::fromLatin1(kLyricsFlowRoot)
                   + QStringLiteral("/api/community/lyrics/")
                   + QString::fromUtf8(QUrl::toPercentEncoding(songId)));
    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QJsonArray available = res.body.toObject().value(QStringLiteral("available")).toArray();
    const int limit = std::min<int>(available.size(), 3);
    for (int i = 0; i < limit && !http.isCancelled(); ++i) {
        const QJsonObject entry = available[i].toObject();
        const QString stream = cleanText(entry.value(QStringLiteral("stream_url")).toString());
        if (stream.isEmpty())
            continue;
        const QUrl streamUrl = QUrl(QString::fromLatin1(kLyricsFlowRoot)).resolved(QUrl(stream));
        if (streamUrl.scheme() != QLatin1String("https") && streamUrl.scheme() != QLatin1String("http"))
            continue;
        const auto raw = http.getRaw(streamUrl,
            QByteArrayLiteral("application/ttml+xml, application/xml, text/xml;q=0.9"));
        if (!raw.ok() || raw.body.isEmpty())
            continue;
        const QString text = QString::fromUtf8(raw.body).trimmed();
        if (!text.isEmpty() && looksLikeTtml(text)) {
            const QString author = cleanText(entry.value(QStringLiteral("author")).toString());
            const QString nickname = cleanText(entry.value(QStringLiteral("nickname")).toString());
            LyricsProvider::LyricsAsset asset;
            asset.text = text;
            asset.format = QStringLiteral("ttml");
            asset.source = QStringLiteral("lyricsflow-community");
            asset.timed = LyricsParser::isTimedTtml(text);
            asset.communityAuthor = nickname.isEmpty() ? author : nickname;
            if (!author.isEmpty()) {
                asset.communityAuthorUrl = QStringLiteral("https://trylyricsflow.com/")
                    + QString::fromUtf8(QUrl::toPercentEncoding(author));
            }
            return asset;
        }
    }
    return std::nullopt;
}

std::optional<LyricsProvider::LyricsAsset> fetchLyricsFlowLyrics(
    WorkerHttp &http,
    const QString &songId,
    const QString &storefront)
{
    if (songId.isEmpty() || http.isCancelled())
        return std::nullopt;
    QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/lyrics"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("song"), songId);
    q.addQueryItem(QStringLiteral("storefront"), storefront);
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QJsonObject body = res.body.toObject();
    const QString text = cleanText(body.value(QStringLiteral("syncedLyrics")).toString());
    if (text.isEmpty() || !looksLikeTtml(text))
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = QStringLiteral("ttml");
    asset.source = QStringLiteral("lyricsflow");
    asset.timed = LyricsParser::isTimedTtml(text);
    asset.wordLevel = isWordLevelLyricsFlowLyrics(body, text);
    return asset;
}

QStringList lyricsFlowCandidateArtistIds(WorkerHttp &http, const QString &songId)
{
    if (songId.isEmpty() || http.isCancelled())
        return {};
    QUrl url(QString::fromLatin1(kLyricsFlowRoot)
             + QStringLiteral("/v1/catalog/us/songs/")
             + QString::fromUtf8(QUrl::toPercentEncoding(songId)));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("l"), QStringLiteral("en-US"));
    q.addQueryItem(QStringLiteral("include"), QStringLiteral("artists"));
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return {};
    const QJsonArray data = res.body.toObject().value(QStringLiteral("data")).toArray();
    if (data.isEmpty())
        return {};
    const QJsonArray artists = data.first().toObject()
        .value(QStringLiteral("relationships")).toObject()
        .value(QStringLiteral("artists")).toObject()
        .value(QStringLiteral("data")).toArray();
    QStringList ids;
    for (const QJsonValue &v : artists) {
        const QString id = jsonString(v.toObject().value(QStringLiteral("id")));
        if (!id.isEmpty())
            ids.append(id);
    }
    return ids;
}

std::optional<LyricsProvider::LyricsAsset> resolveLyricsFlowEditionLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track,
    const LyricsProvider::LyricsFlowResolved &resolved)
{
    QSet<QString> albumBases;
    const QString k1 = albumKey(resolved.candidate.album);
    const QString k2 = albumKey(track.album);
    if (!k1.isEmpty())
        albumBases.insert(k1);
    if (!k2.isEmpty())
        albumBases.insert(k2);
    if (albumBases.isEmpty() || http.isCancelled())
        return std::nullopt;

    QStringList artistIds = lyricsFlowCandidateArtistIds(http, resolved.candidate.id);
    if (artistIds.isEmpty())
        artistIds = lyricsFlowArtistIds(http, track, QStringLiteral("us"));
    if (artistIds.isEmpty() || http.isCancelled())
        return std::nullopt;

    QVector<LyricsFlowAlbum> editions;
    QSet<QString> seenIds;
    const int artistLimit = std::min<int>(artistIds.size(), kLyricsFlowEditionArtistAttempts);
    for (int i = 0; i < artistLimit && !http.isCancelled(); ++i) {
        for (const QJsonValue &v : lyricsFlowArtistAlbums(http, artistIds[i])) {
            auto alb = lyricsFlowAlbumFrom(v);
            if (!alb.has_value()
                || alb->id == resolved.candidate.albumId
                || !albumBases.contains(albumKey(alb->name))
                || seenIds.contains(alb->id)) {
                continue;
            }
            seenIds.insert(alb->id);
            editions.push_back(std::move(*alb));
        }
        if (!editions.isEmpty())
            break;
    }
    if (editions.isEmpty() || http.isCancelled())
        return std::nullopt;

    std::sort(editions.begin(), editions.end(), [](const LyricsFlowAlbum &a, const LyricsFlowAlbum &b) {
        return (a.rating == QLatin1String("explicit")) > (b.rating == QLatin1String("explicit"));
    });

    int attempts = 0;
    std::optional<LyricsProvider::LyricsAsset> best;
    int bestRank = -100;
    const int albLimit = std::min<int>(editions.size(), kLyricsFlowEditionAlbumAttempts);
    for (int i = 0; i < albLimit && !http.isCancelled(); ++i) {
        struct TrackMatch {
            QString id;
            double delta = std::numeric_limits<double>::infinity();
        };
        QVector<TrackMatch> matches;
        for (const QJsonValue &v : lyricsFlowAlbumTracks(http, editions[i])) {
            const QJsonObject obj = v.toObject();
            const QJsonObject attrs = obj.value(QStringLiteral("attributes")).toObject();
            const QString id = jsonString(obj.value(QStringLiteral("id")));
            if (id.isEmpty() || matchTitle(attrs.value(QStringLiteral("name")).toString(), track.title) < 2.0)
                continue;
            double durMs = 0.0;
            double delta = std::numeric_limits<double>::infinity();
            if (jsonFiniteDouble(attrs.value(QStringLiteral("durationInMillis")), durMs)
                && track.durationSeconds > 0.0) {
                delta = std::abs(durMs / 1000.0 - track.durationSeconds);
                if (delta > kMaxLyricsFlowDurationDeltaSeconds)
                    continue;
            }
            matches.push_back({id, delta});
        }
        std::sort(matches.begin(), matches.end(), [](const TrackMatch &a, const TrackMatch &b) {
            return a.delta < b.delta;
        });

        for (const auto &m : matches) {
            if (http.isCancelled() || attempts >= kLyricsFlowEditionLyricsAttempts)
                return best;
            ++attempts;
            auto lyr = fetchLyricsFlowLyrics(http, m.id, resolved.storefront);
            if (!lyr.has_value())
                continue;
            lyr->rating = editions[i].rating;
            const int rank = lyricsFlowRank(lyr);
            if (rank > bestRank) {
                best = std::move(lyr);
                bestRank = rank;
            }
            if (bestRank >= kLyricsFlowExplicitWordRank)
                return best;
        }
    }
    return best;
}

std::optional<LyricsProvider::LyricsAsset> resolveLyricsFlowCatalogLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track,
    const LyricsProvider::LyricsFlowResolved &resolved)
{
    auto primary = fetchLyricsFlowLyrics(http, resolved.candidate.id, resolved.storefront);
    if (primary.has_value())
        primary->rating = resolved.candidate.rating;
    if (lyricsFlowRank(primary) >= kLyricsFlowExplicitWordRank || http.isCancelled())
        return primary;

    auto edition = resolveLyricsFlowEditionLyrics(http, track, resolved);
    if (lyricsFlowRank(edition) > lyricsFlowRank(primary))
        return edition;
    return primary.has_value() ? primary : edition;
}

// --- Unison (Better Lyrics) ---

QString cleanUnisonArtist(const QString &artist)
{
    static const QRegularExpression topicRe(QStringLiteral("\\s*-\\s*topic$"),
        QRegularExpression::CaseInsensitiveOption);
    QString out = artist.trimmed();
    out.remove(topicRe);
    return out.trimmed();
}

std::optional<LyricsProvider::LyricsAsset> resolveUnisonLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    const QString artist = cleanUnisonArtist(track.artist);
    if (track.title.isEmpty() || artist.isEmpty() || http.isCancelled())
        return std::nullopt;

    QUrl url(QString::fromLatin1(kUnisonRoot) + QStringLiteral("/lyrics"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("song"), track.title);
    q.addQueryItem(QStringLiteral("artist"), artist);
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QJsonObject root = res.body.toObject();
    if (!root.value(QStringLiteral("success")).toBool(false) || !root.value(QStringLiteral("data")).isObject())
        return std::nullopt;

    const QJsonObject data = root.value(QStringLiteral("data")).toObject();
    const QString respSong = cleanText(data.value(QStringLiteral("song")).toString());
    const QString respArtist = cleanText(data.value(QStringLiteral("artist")).toString());
    if ((!respSong.isEmpty() && matchTitle(respSong, track.title) < 3.0)
        || (!respArtist.isEmpty() && matchArtist(respArtist, track.artist) == 0.0)) {
        return std::nullopt;
    }

    const QString text = cleanText(data.value(QStringLiteral("lyrics")).toString());
    if (text.isEmpty() || text.toUtf8().size() > kMaxLocalLyricsBytes)
        return std::nullopt;

    QString format;
    if (looksLikeTtml(text))
        format = QStringLiteral("ttml");
    else if (looksLikeLrc(text))
        format = QStringLiteral("lrc");
    else
        return std::nullopt;

    const QJsonObject sub = data.value(QStringLiteral("submitter")).toObject();
    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = format;
    asset.source = QStringLiteral("unison");
    asset.timed = (format == QLatin1String("ttml")) ? LyricsParser::isTimedTtml(text) : true;
    asset.communityAuthor = cleanText(sub.value(QStringLiteral("displayName")).toString());
    const QString keyId = cleanText(sub.value(QStringLiteral("keyId")).toString());
    if (!keyId.isEmpty()) {
        asset.communityAuthorUrl = QString::fromLatin1(kUnisonRoot)
            + QStringLiteral("/curator/")
            + QString::fromUtf8(QUrl::toPercentEncoding(keyId));
    }
    return asset;
}

// --- Paxsenix ---

std::optional<LyricsProvider::LyricsAsset> resolvePaxsenixLyrics(
    WorkerHttp &http,
    const std::optional<LyricsProvider::LyricsFlowResolved> &flowTrack)
{
    if (!flowTrack.has_value() || http.isCancelled())
        return std::nullopt;
    static const QRegularExpression digitsRe(QStringLiteral("^\\d+$"));
    const QString songId = flowTrack->candidate.id;
    if (!digitsRe.match(songId).hasMatch())
        return std::nullopt;

    QUrl url(QString::fromLatin1(kPaxsenixRoot) + QStringLiteral("/apple-music/lyrics"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("id"), songId);
    q.addQueryItem(QStringLiteral("v"), QStringLiteral("2"));
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QString text = cleanText(res.body.toObject().value(QStringLiteral("ttmlContent")).toString());
    if (text.isEmpty() || text.toUtf8().size() > kMaxLocalLyricsBytes || !looksLikeTtml(text))
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = QStringLiteral("ttml");
    asset.source = QStringLiteral("paxsenix");
    asset.timed = LyricsParser::isTimedTtml(text);
    return asset;
}

// --- Better Lyrics (TTML + QQ QRC) ---

QUrl betterLyricsUrl(const QString &path, const LyricsProvider::TrackQuery &track)
{
    QUrl url(QString::fromLatin1(kBetterLyricsRoot) + path);
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("s"), track.title);
    q.addQueryItem(QStringLiteral("a"), track.artist);
    if (!track.album.isEmpty())
        q.addQueryItem(QStringLiteral("al"), track.album);
    if (track.durationSeconds > 0.0)
        q.addQueryItem(QStringLiteral("d"), QString::number(static_cast<qint64>(std::llround(track.durationSeconds))));
    url.setQuery(q);
    return url;
}

std::optional<LyricsProvider::LyricsAsset> resolveBetterLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    if (track.title.isEmpty() || http.isCancelled())
        return std::nullopt;
    const auto res = http.getJson(betterLyricsUrl(QStringLiteral("/getLyrics"), track));
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QString text = cleanText(res.body.toObject().value(QStringLiteral("ttml")).toString());
    if (text.isEmpty() || text.toUtf8().size() > kMaxLocalLyricsBytes || !looksLikeTtml(text))
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = QStringLiteral("ttml");
    asset.source = QStringLiteral("betterlyrics");
    asset.timed = LyricsParser::isTimedTtml(text);
    return asset;
}

std::optional<LyricsProvider::LyricsAsset> resolveBetterLyricsQq(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    if (track.title.isEmpty() || http.isCancelled())
        return std::nullopt;
    const auto res = http.getJson(betterLyricsUrl(QStringLiteral("/qq/getLyrics"), track));
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QString text = cleanText(res.body.toObject().value(QStringLiteral("lyrics")).toString());
    if (text.isEmpty() || text.toUtf8().size() > kMaxLocalLyricsBytes || !looksLikeQrc(text))
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = QStringLiteral("qrc");
    asset.source = QStringLiteral("betterlyrics-qq");
    asset.timed = true;
    return asset;
}

// --- lrc.red ---

// Search wants plain names, so drop "(feat. ...)", "- 2011 Remaster" and the like.
QString lrcRedSearchTitle(const QString &title)
{
    static const QRegularExpression extrasRe(
        QStringLiteral("\\s*[\\(\\[][^\\)\\]]*[\\)\\]]|\\s+-\\s+.*$|\\s+(?:feat|ft)\\.?\\s.*$"),
        QRegularExpression::CaseInsensitiveOption);
    QString plain = title;
    plain.remove(extrasRe);
    plain = plain.simplified();
    return plain.isEmpty() ? title : plain;
}

QString lrcRedBestIsrc(const QJsonArray &hits, const LyricsProvider::TrackQuery &track)
{
    static const QRegularExpression isrcRe(QStringLiteral("^[A-Z0-9]{12}$"));
    const QString wantedVersion = alternateRecordingPhrase(track.title);
    QString best;
    double bestScore = 0.0;
    for (const QJsonValue &v : hits) {
        const QJsonObject hit = v.toObject();
        const QString isrc = hit.value(QStringLiteral("isrc")).toString();
        const QString title = cleanText(hit.value(QStringLiteral("title")).toString());
        if (!isrcRe.match(isrc).hasMatch() || alternateRecordingPhrase(title) != wantedVersion)
            continue;

        const double titleScore = std::max(matchTitle(title, track.title),
            matchTitle(lrcRedSearchTitle(title), lrcRedSearchTitle(track.title)));
        const double artistScore = matchArtist(
            cleanText(hit.value(QStringLiteral("artist")).toString()), track.artist);
        if (titleScore < 3.0 || (!track.artist.isEmpty() && artistScore == 0.0))
            continue;

        double score = titleScore * 2.0 + artistScore * 2.0;
        double duration = 0.0;
        if (track.durationSeconds > 0.0
            && jsonFiniteDouble(hit.value(QStringLiteral("duration")), duration) && duration > 0.0) {
            const double delta = std::abs(duration - track.durationSeconds);
            if (delta > kMaxDurationDeltaSeconds)
                continue;
            score -= delta;
        }
        score += 0.2 * albumNameScore(cleanText(hit.value(QStringLiteral("album")).toString()), track.album);
        // Timing made by a model is only used when nobody timed the song by hand.
        if (hit.value(QStringLiteral("byModel")).toBool())
            score -= 3.0;
        if (best.isEmpty() || score > bestScore) {
            best = isrc;
            bestScore = score;
        }
    }
    return best;
}

std::optional<LyricsProvider::LyricsAsset> resolveLrcRedLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    if (track.title.isEmpty() || http.isCancelled())
        return std::nullopt;

    static const QRegularExpression artistSplitRe(QStringLiteral("\\s*[,;]\\s*|\\s+(?:feat|ft)\\.?\\s+"),
        QRegularExpression::CaseInsensitiveOption);
    const QString mainArtist = track.artist.section(artistSplitRe, 0, 0).trimmed();
    QUrl url(QString::fromLatin1(kLrcRedRoot) + QStringLiteral("/search.json"));
    QUrlQuery q;
    // A literal + would be read as a space.
    q.addQueryItem(QStringLiteral("q"), QString::fromLatin1(QUrl::toPercentEncoding(
        (lrcRedSearchTitle(track.title) + QLatin1Char(' ') + mainArtist).trimmed())));
    url.setQuery(q);

    const auto search = http.getJson(url);
    if (search.status != 200 || !search.body.isObject() || http.isCancelled())
        return std::nullopt;
    const QString isrc = lrcRedBestIsrc(
        search.body.toObject().value(QStringLiteral("hits")).toArray(), track);
    if (isrc.isEmpty())
        return std::nullopt;

    const auto raw = http.getRaw(QUrl(QString::fromLatin1(kLrcRedRoot) + QStringLiteral("/s/%1.ttml").arg(isrc)),
        QByteArrayLiteral("application/ttml+xml"));
    const QString text = QString::fromUtf8(raw.body).trimmed();
    if (!raw.ok() || !looksLikeTtml(text))
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = text;
    asset.format = QStringLiteral("ttml");
    asset.source = QStringLiteral("lrc.red");
    asset.timed = LyricsParser::isTimedTtml(text);
    return asset;
}

// --- LiriQo ---

std::optional<std::pair<QString, QString>> extractLiriqoCandidate(const QJsonObject &cand)
{
    const QString ttml = cleanText(cand.value(QStringLiteral("ttml")).toString());
    if (looksLikeTtml(ttml))
        return std::make_pair(ttml, QStringLiteral("ttml"));

    const QJsonArray timed = cand.value(QStringLiteral("timed")).toArray();
    const QJsonObject wordsMap = cand.value(QStringLiteral("words")).toObject();
    QStringList paragraphs;
    for (const QJsonValue &lv : timed) {
        if (!lv.isObject())
            continue;
        const QJsonObject line = lv.toObject();
        const QString lineText = cleanText(line.value(QStringLiteral("text")).toString());
        double start = -1.0;
        if (line.value(QStringLiteral("isInstrumental")).toBool(false)
            || lineText.isEmpty()
            || !jsonFiniteDouble(line.value(QStringLiteral("start")), start)
            || start < 0.0) {
            continue;
        }
        double end = -1.0;
        const bool hasEnd = jsonFiniteDouble(line.value(QStringLiteral("end")), end) && end > start;
        const QString endAttr = hasEnd ? QStringLiteral(" end=\"%1ms\"").arg(end, 0, 'f', 0) : QString();
        const QString agent = cleanText(line.value(QStringLiteral("agent")).toString());
        const QString agentAttr = !agent.isEmpty()
            ? QStringLiteral(" ttm:agent=\"%1\"").arg(escapeLyricXml(agent))
            : QString();

        QJsonArray wordsArr = line.value(QStringLiteral("words")).toArray();
        if (wordsArr.isEmpty()) {
            const QString idKey = jsonString(line.value(QStringLiteral("id")));
            if (!idKey.isEmpty())
                wordsArr = wordsMap.value(idKey).toArray();
        }

        bool usableWords = !wordsArr.isEmpty();
        QString joinedWords;
        QString spans;
        if (usableWords) {
            for (const QJsonValue &wv : wordsArr) {
                if (!wv.isObject()) {
                    usableWords = false;
                    break;
                }
                const QJsonObject w = wv.toObject();
                double ws = -1.0;
                double we = -1.0;
                if (!w.value(QStringLiteral("text")).isString()
                    || !jsonFiniteDouble(w.value(QStringLiteral("start")), ws)
                    || ws < 0.0
                    || !jsonFiniteDouble(w.value(QStringLiteral("end")), we)
                    || we <= ws) {
                    usableWords = false;
                    break;
                }
                const QString wt = w.value(QStringLiteral("text")).toString();
                joinedWords += wt;
                spans += QStringLiteral("<span begin=\"%1ms\" end=\"%2ms\">%3</span>")
                    .arg(ws, 0, 'f', 0)
                    .arg(we, 0, 'f', 0)
                    .arg(escapeLyricXml(wt));
            }
            if (usableWords && joinedWords.trimmed() != lineText)
                usableWords = false;
        }

        const QString bodyText = usableWords ? spans : escapeLyricXml(lineText);
        paragraphs.append(QStringLiteral("<p begin=\"%1ms\"%2%3>%4</p>")
            .arg(start, 0, 'f', 0)
            .arg(endAttr, agentAttr, bodyText));
    }

    if (!paragraphs.isEmpty()) {
        const QString xml = QStringLiteral(
            "<tt xmlns=\"http://www.w3.org/ns/ttml\" xmlns:ttm=\"http://www.w3.org/ns/ttml#metadata\">"
            "<body><div>%1</div></body></tt>").arg(paragraphs.join(QString()));
        return std::make_pair(xml, QStringLiteral("ttml"));
    }

    const QString qrc = cleanText(cand.value(QStringLiteral("qrc")).toString());
    if (!qrc.isEmpty() && looksLikeQrc(qrc))
        return std::make_pair(qrc, QStringLiteral("qrc"));
    const QString lrc = cleanText(cand.value(QStringLiteral("lrc")).toString());
    if (!lrc.isEmpty() && looksLikeLrc(lrc))
        return std::make_pair(lrc, QStringLiteral("lrc"));
    return std::nullopt;
}

std::optional<LyricsProvider::LyricsAsset> resolveLiriqoLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    if (track.title.isEmpty() || http.isCancelled())
        return std::nullopt;

    QUrl url(QString::fromLatin1(kLiriqoRoot) + QStringLiteral("/lyrics"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("title"), track.title);
    q.addQueryItem(QStringLiteral("artist"), track.artist);
    q.addQueryItem(QStringLiteral("fast"), QStringLiteral("1"));
    if (!track.album.isEmpty())
        q.addQueryItem(QStringLiteral("album"), track.album);
    if (track.durationSeconds > 0.0)
        q.addQueryItem(QStringLiteral("duration"), QString::number(track.durationSeconds, 'f', 2));
    url.setQuery(q);

    const auto res = http.getJson(url);
    if (res.status != 200 || !res.body.isObject())
        return std::nullopt;
    const QJsonObject body = res.body.toObject();
    if (body.contains(QStringLiteral("error")) && !body.value(QStringLiteral("error")).isNull()
        && !body.value(QStringLiteral("error")).toString().isEmpty()) {
        return std::nullopt;
    }

    if (body.value(QStringLiteral("metadata")).isObject()) {
        const QJsonObject meta = body.value(QStringLiteral("metadata")).toObject();
        const QString mt = cleanText(meta.value(QStringLiteral("title")).toString());
        const QString ma = cleanText(meta.value(QStringLiteral("artist")).toString());
        double md = 0.0;
        if (!mt.isEmpty()
            && (matchTitle(mt, track.title) < 3.0
                || (!alternateRecordingPhrase(mt).isEmpty()
                    && alternateRecordingPhrase(mt) != alternateRecordingPhrase(track.title)))) {
            return std::nullopt;
        }
        if (!ma.isEmpty() && !track.artist.isEmpty() && matchArtist(ma, track.artist) == 0.0)
            return std::nullopt;
        if (jsonFiniteDouble(meta.value(QStringLiteral("duration")), md)
            && track.durationSeconds > 0.0
            && std::abs(md - track.durationSeconds) > kMaxDurationDeltaSeconds) {
            return std::nullopt;
        }
    }

    QVector<QJsonObject> candidates;
    if (body.value(QStringLiteral("primary")).isObject())
        candidates.push_back(body.value(QStringLiteral("primary")).toObject());
    for (const QJsonValue &tv : body.value(QStringLiteral("tracks")).toArray()) {
        if (tv.isObject())
            candidates.push_back(tv.toObject());
    }

    for (const QJsonObject &cand : candidates) {
        auto extracted = extractLiriqoCandidate(cand);
        if (!extracted.has_value() || extracted->first.toUtf8().size() > kMaxLocalLyricsBytes)
            continue;
        QString provider = cleanText(cand.value(QStringLiteral("upstreamProvider")).toString());
        if (provider.isEmpty())
            provider = cleanText(cand.value(QStringLiteral("lyricsSource")).toString());
        if (provider.isEmpty())
            provider = cleanText(cand.value(QStringLiteral("provider")).toString());

        LyricsProvider::LyricsAsset asset;
        asset.text = extracted->first;
        asset.format = extracted->second;
        asset.timed = (asset.format == QLatin1String("ttml")) ? LyricsParser::isTimedTtml(asset.text) : true;
        asset.source = provider.isEmpty()
            ? QStringLiteral("LiriQo")
            : QStringLiteral("LiriQo · %1").arg(provider);
        return asset;
    }
    return std::nullopt;
}

// --- AMLL TTML DB ---

QVector<LyricsProvider::AmllIndexEntry> parseAmllIndex(const QByteArray &raw)
{
    QVector<LyricsProvider::AmllIndexEntry> entries;
    const QList<QByteArray> lines = raw.split('\n');
    entries.reserve(lines.size());
    for (QByteArray line : lines) {
        line = line.trimmed();
        if (line.isEmpty())
            continue;
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(line, &err);
        if (err.error != QJsonParseError::NoError || !doc.isObject())
            continue;
        const QJsonObject obj = doc.object();
        const QString file = obj.value(QStringLiteral("rawLyricFile")).toString();
        if (file.isEmpty())
            continue;

        LyricsProvider::AmllIndexEntry entry;
        entry.rawLyricFile = file;
        const QJsonArray meta = obj.value(QStringLiteral("metadata")).toArray();
        for (const QJsonValue &mv : meta) {
            const QJsonArray pair = mv.toArray();
            if (pair.size() < 2)
                continue;
            const QString key = pair[0].toString();
            const QJsonArray vals = pair[1].toArray();
            QStringList *target = nullptr;
            if (key == QLatin1String("musicName"))
                target = &entry.musicNames;
            else if (key == QLatin1String("artists"))
                target = &entry.artists;
            else if (key == QLatin1String("album"))
                target = &entry.albums;
            if (!target)
                continue;
            for (const QJsonValue &sv : vals) {
                if (sv.isString())
                    target->append(sv.toString());
            }
        }
        entries.push_back(std::move(entry));
    }
    return entries;
}

std::optional<double> scoreAmllRawEntry(const LyricsProvider::AmllIndexEntry &entry,
                                        const LyricsProvider::TrackQuery &track)
{
    double titleScore = 0.0;
    for (const QString &t : entry.musicNames)
        titleScore = std::max(titleScore, matchTitle(t, track.title));
    if (titleScore < 3.0)
        return std::nullopt;

    double artistScore = 0.0;
    if (!track.artist.isEmpty()) {
        for (const QString &a : entry.artists)
            artistScore = std::max(artistScore, matchArtist(a, track.artist));
        if (artistScore == 0.0)
            return std::nullopt;
    }

    double albumScore = 0.0;
    if (!track.album.isEmpty()) {
        for (const QString &al : entry.albums)
            albumScore = std::max(albumScore, matchTitle(al, track.album));
    }
    return titleScore * 2.0 + artistScore * 2.0 + albumScore;
}

// --- LRCLIB ---

QUrl lrcLibUrl(const QString &endpoint, const LyricsProvider::TrackQuery &track, bool includeAlbum)
{
    QUrl url(QString::fromLatin1(kLrcLibRoot) + endpoint);
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("artist_name"), track.artist);
    q.addQueryItem(QStringLiteral("track_name"), track.title);
    if (includeAlbum && !track.album.isEmpty())
        q.addQueryItem(QStringLiteral("album_name"), track.album);
    if (track.durationSeconds > 0.0)
        q.addQueryItem(QStringLiteral("duration"), QString::number(track.durationSeconds, 'f', 2));
    url.setQuery(q);
    return url;
}

std::optional<LyricsProvider::LyricsAsset> resolveLrcLibLyrics(
    WorkerHttp &http,
    const LyricsProvider::TrackQuery &track)
{
    if (track.title.isEmpty() || http.isCancelled())
        return std::nullopt;

    auto extractCandidate = [](const QJsonObject &obj) -> QString {
        if (obj.value(QStringLiteral("instrumental")).toBool(false))
            return QString();
        return obj.value(QStringLiteral("syncedLyrics")).toString();
    };

    const auto exact = http.getJson(lrcLibUrl(QStringLiteral("get"), track, true));
    if (exact.status == 200 && exact.body.isObject()) {
        const QString lrc = extractCandidate(exact.body.toObject());
        if (!lrc.isEmpty()) {
            LyricsProvider::LyricsAsset asset;
            asset.text = lrc;
            asset.format = QStringLiteral("lrc");
            asset.source = QStringLiteral("lrclib");
            asset.timed = true;
            return asset;
        }
        return std::nullopt;
    }
    if (exact.status != 404 || http.isCancelled())
        return std::nullopt;

    const auto search = http.getJson(lrcLibUrl(QStringLiteral("search"), track, false));
    if (search.status != 200 || !search.body.isArray())
        return std::nullopt;

    QString bestLrc;
    int bestScore = -1;
    double bestDelta = std::numeric_limits<double>::infinity();

    for (const QJsonValue &v : search.body.toArray()) {
        if (!v.isObject())
            continue;
        const QJsonObject obj = v.toObject();
        double dur = 0.0;
        const bool hasDur = jsonFiniteDouble(obj.value(QStringLiteral("duration")), dur) && dur > 0.0;
        const double delta = (track.durationSeconds > 0.0 && hasDur)
            ? std::abs(dur - track.durationSeconds)
            : 0.0;
        if (delta > kMaxDurationDeltaSeconds)
            continue;

        int score = 0;
        if (containsEither(cleanText(obj.value(QStringLiteral("artistName")).toString()), track.artist))
            score += 2;
        if (containsEither(cleanText(obj.value(QStringLiteral("trackName")).toString()), track.title))
            score += 3;
        if (score < 2)
            continue;

        if (score > bestScore || (score == bestScore && delta < bestDelta)) {
            bestScore = score;
            bestDelta = delta;
            bestLrc = extractCandidate(obj);
        }
    }

    if (bestLrc.isEmpty())
        return std::nullopt;

    LyricsProvider::LyricsAsset asset;
    asset.text = bestLrc;
    asset.format = QStringLiteral("lrc");
    asset.source = QStringLiteral("lrclib");
    asset.timed = true;
    return asset;
}

} // namespace

void LyricsProvider::AbortChannel::set(QObject *obj)
{
    QMutexLocker lock(&mutex);
    target = obj;
}

void LyricsProvider::AbortChannel::abort()
{
    QMutexLocker lock(&mutex);
    if (target)
        QMetaObject::invokeMethod(target, "abortActive", Qt::QueuedConnection);
}

LyricsProvider::LyricsProvider(QObject *parent)
    : QObject(parent)
    , m_caches(std::make_shared<SharedCaches>())
{
}

LyricsProvider::~LyricsProvider()
{
    cancelActiveJob(true);
}

namespace {
QString trackOverrideKey(const QString &title, const QString &artist)
{
    const QString identity = title.trimmed().toLower() + QLatin1Char('\x1f') + artist.trimmed().toLower();
    return QStringLiteral("lyricsOverrides/")
        + QString::fromLatin1(QCryptographicHash::hash(identity.toUtf8(), QCryptographicHash::Sha1).toHex());
}
}

void LyricsProvider::setTrackOverride(const QString &title, const QString &artist,
                                      const QString &sourceId,
                                      const QString &searchTitle, const QString &searchArtist)
{
    QSettings settings;
    const QString key = trackOverrideKey(title, artist);
    if (sourceId.isEmpty() && searchTitle.isEmpty() && searchArtist.isEmpty()) {
        settings.remove(key);
        return;
    }
    settings.setValue(key, QVariantMap{
        {QStringLiteral("source"), sourceId},
        {QStringLiteral("title"), searchTitle},
        {QStringLiteral("artist"), searchArtist},
    });
}

QVariantMap LyricsProvider::trackOverride(const QString &title, const QString &artist)
{
    return QSettings().value(trackOverrideKey(title, artist)).toMap();
}

QVariantList LyricsProvider::sourceList()
{
    QVariantList list;
    for (const Source &source : sources())
        list.append(QVariantMap{{QStringLiteral("id"), source.id}, {QStringLiteral("label"), source.label}});
    return list;
}

const QList<LyricsProvider::Source> &LyricsProvider::sources()
{
    static const QList<Source> sources{
        {Resolver::FlowCommunity, QStringLiteral("lyricsflow-community"), QStringLiteral("LyricsFlow Community")},
        {Resolver::Unison, QStringLiteral("unison"), QStringLiteral("Unison (Better Lyrics)")},
        {Resolver::FlowCatalog, QStringLiteral("lyricsflow-catalog"), QStringLiteral("LyricsFlow Catalog")},
        {Resolver::Paxsenix, QStringLiteral("paxsenix"), QStringLiteral("Paxsenix")},
        {Resolver::BetterLyrics, QStringLiteral("better-lyrics"), QStringLiteral("Better Lyrics TTML")},
        {Resolver::LrcRed, QStringLiteral("lrc-red"), QStringLiteral("lrc.red")},
        {Resolver::BetterLyricsQq, QStringLiteral("better-lyrics-qq"), QStringLiteral("Better Lyrics QQ")},
        {Resolver::Liriqo, QStringLiteral("liriqo"), QStringLiteral("LiriQo")},
        {Resolver::Amll, QStringLiteral("amll-ttml-db"), QStringLiteral("AMLL TTML DB")},
        {Resolver::LrcLib, QStringLiteral("lrclib"), QStringLiteral("LRCLIB")},
    };
    return sources;
}

QStringList LyricsProvider::normalizeSourcePreferences(const QStringList &saved)
{
    // Persist one ordered list, with a leading ! for disabled sources.
    QSet<QString> known;
    for (const auto &source : sources())
        known.insert(source.id);

    QStringList result;
    for (const QString &entry : saved) {
        const QString id = entry.startsWith(QLatin1Char('!')) ? entry.mid(1) : entry;
        if (known.remove(id))
            result.append(entry);
    }
    for (const auto &source : sources()) {
        if (known.contains(source.id))
            result.append(source.id);
    }
    return result;
}

QString LyricsProvider::cacheDirectory()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/lyrics-cache");
}

void LyricsProvider::cancel()
{
    cancelActiveJob(false);
}

void LyricsProvider::cancelActiveJob(bool waitForAll)
{
    if (m_activeJob.cancelled)
        m_activeJob.cancelled->store(true, std::memory_order_release);
    if (m_activeJob.abortChannel)
        m_activeJob.abortChannel->abort();
    m_activeJob.cancelled.reset();
    m_activeJob.abortChannel.reset();

    if (waitForAll) {
        const auto threads = m_liveThreads;
        m_liveThreads.clear();
        for (QThread *t : threads) {
            if (!t)
                continue;
            t->disconnect(this);
            t->wait(3000);
            delete t;
        }
    }
}

quint64 LyricsProvider::fetch(const TrackQuery &rawTrack)
{
    TrackQuery track;
    track.title = cleanText(rawTrack.title);
    track.artist = cleanText(rawTrack.artist);
    track.album = cleanText(rawTrack.album);
    track.durationSeconds = std::isfinite(rawTrack.durationSeconds)
        ? std::max(0.0, rawTrack.durationSeconds)
        : 0.0;

    const QVariantMap choice = trackOverride(track.title, track.artist);
    const QString forcedSource = choice.value(QStringLiteral("source")).toString();
    const QString searchTitle = cleanText(choice.value(QStringLiteral("title")).toString());
    const QString searchArtist = cleanText(choice.value(QStringLiteral("artist")).toString());
    if (!searchTitle.isEmpty() || !searchArtist.isEmpty()) {
        if (!searchTitle.isEmpty())
            track.title = searchTitle;
        if (!searchArtist.isEmpty())
            track.artist = searchArtist;
        // The player's album belongs to the name being replaced.
        track.album.clear();
    }

    cancelActiveJob(false);
    const quint64 reqId = ++m_nextRequestId;

    auto buildParsedBundle = [](const LyricsAsset &asset, QVariantMap &creditsMapOut) -> QVariantList {
        creditsMapOut.clear();
        if (asset.text.isEmpty())
            return {};
        LyricsParser::LyricsCredits credits;
        QVariantList lines = LyricsParser::parseLyrics(asset.text, asset.format, &credits);
        if (!asset.communityAuthor.trimmed().isEmpty() && credits.syncers.isEmpty()) {
            credits.syncers.append(asset.communityAuthor.trimmed());
            credits.syncerUrl = asset.communityAuthorUrl.trimmed();
        }
        const QString displaySource = LyricsParser::sourceDisplayName(asset.source);
        const QString providerUrl = LyricsParser::sourceProviderUrl(asset.source);
        if (!displaySource.isEmpty() && credits.providers.isEmpty()) {
            credits.providers.append(displaySource);
            credits.providerUrl = providerUrl;
        }
        LyricsParser::appendCreditLines(lines, credits);
        creditsMapOut.insert(QStringLiteral("writers"), credits.writers.join(QStringLiteral(", ")));
        creditsMapOut.insert(QStringLiteral("syncer"), credits.syncers.join(QStringLiteral(", ")));
        creditsMapOut.insert(QStringLiteral("syncerUrl"), credits.syncerUrl);
        creditsMapOut.insert(QStringLiteral("uploader"), credits.uploaders.join(QStringLiteral(", ")));
        creditsMapOut.insert(QStringLiteral("uploaderUrl"), credits.uploaderUrl);
        creditsMapOut.insert(QStringLiteral("provider"), displaySource);
        creditsMapOut.insert(QStringLiteral("providerUrl"), credits.providerUrl);
        return lines;
    };

    static const QStringList defaultOrder = normalizeSourcePreferences({});
    const auto preferences = normalizeSourcePreferences(
        QSettings().value(QString::fromLatin1(preferencesKey)).toStringList());
    QStringList enabled;
    QList<Resolver> order;
    const auto &available = sources();
    for (const QString &id : preferences) {
        if (id.startsWith(QLatin1Char('!')))
            continue;
        const auto source = std::find_if(available.cbegin(), available.cend(),
                                         [&id](const Source &entry) { return entry.id == id; });
        enabled.append(id);
        order.append(source->resolver);
    }

    // A source picked for this song is used alone, even if turned off globally.
    for (const Source &source : available) {
        if (source.id == forcedSource) {
            enabled = {source.id};
            order = {source.resolver};
            break;
        }
    }

    if (track.title.isEmpty() || order.isEmpty()) {
        QMetaObject::invokeMethod(this, [this, reqId]() {
            if (reqId == m_nextRequestId)
                emit lyricsResolved(reqId, {}, QString(), QString(), QString(), {});
        }, Qt::QueuedConnection);
        return reqId;
    }

    const QString exactKey = trackKey(track);
    // Keep legacy cache entries for the default waterfall. A different order
    // or enabled set must resolve against its own cached results.
    const QString cacheKey = enabled == defaultOrder ? exactKey
        : QLatin1Char('\x1e') + enabled.join(QLatin1Char(',')) + QLatin1Char('\x1e') + exactKey;

    // Check in-memory cache (exact or within ±2s duration tolerance).
    {
        QMutexLocker lock(&m_caches->mutex);
        QString hitKey;
        if (m_caches->memoryCache.contains(cacheKey)) {
            hitKey = cacheKey;
        } else {
            const int targetDur = static_cast<int>(std::llround(track.durationSeconds));
            if (targetDur > 0) {
                const QString id = trackKeyIdentity(cacheKey);
                int bestDelta = kTrackDurationToleranceSeconds + 1;
                for (auto it = m_caches->memoryCache.constBegin(); it != m_caches->memoryCache.constEnd(); ++it) {
                    if (trackKeyIdentity(it.key()) != id)
                        continue;
                    const int kd = trackKeyDuration(it.key());
                    if (kd <= 0)
                        continue;
                    const int delta = std::abs(kd - targetDur);
                    if (delta <= kTrackDurationToleranceSeconds && delta < bestDelta) {
                        bestDelta = delta;
                        hitKey = it.key();
                    }
                }
            }
        }
        if (!hitKey.isEmpty()) {
            const LyricsAsset cached = m_caches->memoryCache.value(hitKey);
            lock.unlock();
            QVariantMap creditsMap;
            const QVariantList lines = buildParsedBundle(cached, creditsMap);
            const QString displaySrc = LyricsParser::sourceDisplayName(cached.source);
            QMetaObject::invokeMethod(this, [this, reqId, lines, displaySrc, auth = cached.communityAuthor, authUrl = cached.communityAuthorUrl, creditsMap]() {
                if (reqId == m_nextRequestId)
                    emit lyricsResolved(reqId, lines, displaySrc, auth, authUrl, creditsMap);
            }, Qt::QueuedConnection);
            return reqId;
        }
    }

    auto cancelled = std::make_shared<std::atomic<bool>>(false);
    auto abortChannel = std::make_shared<AbortChannel>();
    auto caches = m_caches;
    QPointer<LyricsProvider> self(this);

    QThread *worker = QThread::create([self, reqId, track, exactKey, cacheKey, order, cancelled, abortChannel, caches, buildParsedBundle]() {
        WorkerHttp http(cancelled);
        abortChannel->set(&http);

        struct ScopeGuard {
            std::shared_ptr<AbortChannel> ch;
            ~ScopeGuard() { ch->set(nullptr); }
        } guard{abortChannel};

        auto deliver = [&](const QVariantList &lines, const QString &src, const QString &auth, const QString &authUrl, const QVariantMap &creditsMap) {
            if (cancelled->load(std::memory_order_acquire) || !self)
                return;
            QMetaObject::invokeMethod(self.data(), [self, reqId, lines, src, auth, authUrl, creditsMap]() {
                if (self && reqId == self->m_nextRequestId)
                    emit self->lyricsResolved(reqId, lines, src, auth, authUrl, creditsMap);
            }, Qt::QueuedConnection);
        };

        // 1. Persistent disk cache check.
        const auto persisted = readPersistedLyrics(cacheKey);
        if (persisted.has_value() && persisted->fresh) {
            {
                QMutexLocker lock(&caches->mutex);
                caches->memoryCache.insert(cacheKey, persisted->value);
            }
            QVariantMap creditsMap;
            const QVariantList lines = buildParsedBundle(persisted->value, creditsMap);
            deliver(lines, LyricsParser::sourceDisplayName(persisted->value.source),
                    persisted->value.communityAuthor, persisted->value.communityAuthorUrl, creditsMap);
            return;
        }

        // 2. Provider waterfall.
        std::optional<LyricsAsset> unsyncedFallback;
        auto acceptSynced = [&](std::optional<LyricsAsset> candidate) -> std::optional<LyricsAsset> {
            if (!candidate.has_value())
                return std::nullopt;
            if (!candidate->timed) {
                if (!unsyncedFallback.has_value())
                    unsyncedFallback = std::move(candidate);
                return std::nullopt;
            }
            return candidate;
        };

        auto resolveFlowTrackCached = [&]() -> std::optional<LyricsFlowResolved> {
            {
                QMutexLocker lock(&caches->mutex);
                const auto it = caches->flowTrackCache.constFind(exactKey);
                if (it != caches->flowTrackCache.constEnd())
                    return it->first ? std::optional<LyricsFlowResolved>(it->second) : std::nullopt;
            }
            auto resolved = resolveLyricsFlowTrackUncached(http, track);
            if (!http.isCancelled()) {
                QMutexLocker lock(&caches->mutex);
                if (resolved.has_value())
                    caches->flowTrackCache.insert(exactKey, {true, *resolved});
                else
                    caches->flowTrackCache.insert(exactKey, {false, LyricsFlowResolved{}});
            }
            return resolved;
        };

        std::optional<LyricsAsset> winner;
        for (const Resolver resolver : order) {
            if (http.isCancelled() || winner.has_value())
                break;
            switch (resolver) {
            case Resolver::FlowCommunity:
                if (const auto flowTrack = resolveFlowTrackCached())
                    winner = acceptSynced(fetchLyricsFlowCommunityLyrics(http, flowTrack->candidate.id));
                break;
            case Resolver::Unison:
                winner = acceptSynced(resolveUnisonLyrics(http, track));
                break;
            case Resolver::FlowCatalog:
                if (const auto flowTrack = resolveFlowTrackCached())
                    winner = acceptSynced(resolveLyricsFlowCatalogLyrics(http, track, *flowTrack));
                break;
            case Resolver::Paxsenix:
                winner = acceptSynced(resolvePaxsenixLyrics(http, resolveFlowTrackCached()));
                break;
            case Resolver::BetterLyrics:
                winner = acceptSynced(resolveBetterLyrics(http, track));
                break;
            case Resolver::LrcRed:
                winner = acceptSynced(resolveLrcRedLyrics(http, track));
                break;
            case Resolver::BetterLyricsQq:
                winner = resolveBetterLyricsQq(http, track);
                break;
            case Resolver::Liriqo:
                winner = acceptSynced(resolveLiriqoLyrics(http, track));
                break;
            case Resolver::Amll: {
                const auto flowTrack = resolveFlowTrackCached();
                if (flowTrack.has_value()) {
                    static const QRegularExpression digitsRe(QStringLiteral("^\\d+$"));
                    const QString songId = flowTrack->candidate.id;
                    if (digitsRe.match(songId).hasMatch()) {
                        const QUrl url(QString::fromLatin1(kAmllRoot)
                                       + QStringLiteral("/am-lyrics/%1.ttml").arg(songId));
                        const auto raw = http.getRaw(url,
                            QByteArrayLiteral("application/ttml+xml, application/xml, text/xml;q=0.9"));
                        if (raw.ok() && !raw.body.isEmpty()) {
                            const QString text = QString::fromUtf8(raw.body).trimmed();
                            if (!text.isEmpty() && looksLikeTtml(text)) {
                                LyricsAsset a;
                                a.text = text;
                                a.format = QStringLiteral("ttml");
                                a.source = QStringLiteral("amll-ttml-db");
                                a.timed = LyricsParser::isTimedTtml(text);
                                winner = acceptSynced(std::move(a));
                            }
                        }
                    }
                }
                if (!http.isCancelled() && !winner.has_value()) {
                    QVector<AmllIndexEntry> index;
                    bool loaded = false;
                    {
                        QMutexLocker lock(&caches->mutex);
                        loaded = caches->amllIndexLoaded;
                        if (loaded)
                            index = caches->amllIndex;
                    }
                    if (!loaded) {
                        const auto rawIdx = http.getRaw(
                            QUrl(QString::fromLatin1(kAmllRoot) + QStringLiteral("/metadata/raw-lyrics-index.jsonl")),
                            QByteArrayLiteral("text/plain"));
                        if (rawIdx.ok() && !rawIdx.body.isEmpty()) {
                            index = parseAmllIndex(rawIdx.body);
                            QMutexLocker lock(&caches->mutex);
                            caches->amllIndex = index;
                            caches->amllIndexLoaded = true;
                        }
                    }
                    if (!http.isCancelled() && !index.isEmpty()) {
                        const AmllIndexEntry *bestEntry = nullptr;
                        double bestScore = 0.0;
                        for (const auto &entry : index) {
                            const auto sc = scoreAmllRawEntry(entry, track);
                            if (sc.has_value() && *sc >= bestScore) {
                                bestScore = *sc;
                                bestEntry = &entry;
                            }
                        }
                        if (bestEntry) {
                            const QUrl rawUrl(QString::fromLatin1(kAmllRoot)
                                              + QStringLiteral("/raw-lyrics/")
                                              + QString::fromUtf8(QUrl::toPercentEncoding(bestEntry->rawLyricFile)));
                            const auto rawTtml = http.getRaw(rawUrl,
                                QByteArrayLiteral("application/ttml+xml, application/xml, text/xml;q=0.9"));
                            if (rawTtml.ok() && !rawTtml.body.isEmpty()) {
                                const QString text = QString::fromUtf8(rawTtml.body).trimmed();
                                if (!text.isEmpty() && looksLikeTtml(text)) {
                                    LyricsAsset a;
                                    a.text = text;
                                    a.format = QStringLiteral("ttml");
                                    a.source = QStringLiteral("amll-ttml-db");
                                    a.timed = LyricsParser::isTimedTtml(text);
                                    winner = acceptSynced(std::move(a));
                                }
                            }
                        }
                    }
                }
                break;
            }
            case Resolver::LrcLib:
                winner = acceptSynced(resolveLrcLibLyrics(http, track));
                break;
            }
        }

        if (!http.isCancelled() && !winner.has_value() && unsyncedFallback.has_value())
            winner = std::move(unsyncedFallback);

        if (http.isCancelled())
            return;

        LyricsAsset finalAsset;
        if (winner.has_value() && !winner->text.isEmpty()) {
            finalAsset = std::move(*winner);
            if (finalAsset.timed)
                writePersistedLyrics(cacheKey, finalAsset);
        } else if (persisted.has_value()) {
            finalAsset = persisted->value;
        }

        {
            QMutexLocker lock(&caches->mutex);
            caches->memoryCache.insert(cacheKey, finalAsset);
        }

        QVariantMap creditsMap;
        const QVariantList lines = buildParsedBundle(finalAsset, creditsMap);
        deliver(lines, LyricsParser::sourceDisplayName(finalAsset.source),
                finalAsset.communityAuthor, finalAsset.communityAuthorUrl, creditsMap);
    });

    m_activeJob.id = reqId;
    m_activeJob.cancelled = cancelled;
    m_activeJob.abortChannel = abortChannel;
    m_liveThreads.append(worker);

    connect(worker, &QThread::finished, this, [this, reqId, worker]() {
        m_liveThreads.removeAll(worker);
        if (m_activeJob.id == reqId) {
            m_activeJob.cancelled.reset();
            m_activeJob.abortChannel.reset();
        }
        worker->deleteLater();
    });

    worker->start();
    return reqId;
}

#include "lyricsprovider.moc"
