#include "animatedartprovider.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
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
#include <QStandardPaths>
#include <QUrl>
#include <QUrlQuery>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

#include <algorithm>
#include <cmath>

namespace {

constexpr const char *kLyricsFlowRoot = "https://api.trylyricsflow.com";
constexpr const char *kUserAgent = "yourLyrics/0.6.0";
constexpr int kRequestTimeoutMs = 15000;
constexpr qint64 kCacheTtlMs = 60LL * 60 * 1000;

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
    return 0.0;
}

QString albumIdFromUrl(const QString &value)
{
    static const QRegularExpression re(QStringLiteral("/(?:album|playlist)/[^/]+/(\\d+)(?:[?#]|$)"));
    const auto m = re.match(value.trimmed());
    return m.hasMatch() ? m.captured(1) : QString();
}

QStringList storefronts()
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

struct HttpJsonResult {
    int status = 0;
    QJsonObject object;
};

#ifdef Q_OS_ANDROID
struct HttpRawResult {
    int status = 0;
    QByteArray body;
};

HttpRawResult androidHttpGetRaw(const QUrl &url, const QString &accept, int maxBytes,
                                const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    HttpRawResult out;
    if (!url.isValid() || (cancelled && cancelled->load(std::memory_order_acquire)))
        return out;
    const QJniObject jUrl = QJniObject::fromString(url.toString(QUrl::FullyEncoded));
    const QJniObject jUa = QJniObject::fromString(QString::fromLatin1(kUserAgent));
    const QJniObject jAccept = QJniObject::fromString(accept);
    const QJniObject arrObj = QJniObject::callStaticObjectMethod(
        "com/nurislamaibekuly/yourlyrics/HttpBridge",
        "get",
        "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;II)[B",
        jUrl.object<jstring>(),
        jUa.object<jstring>(),
        jAccept.object<jstring>(),
        static_cast<jint>(kRequestTimeoutMs),
        static_cast<jint>(maxBytes));
    if (!arrObj.isValid() || (cancelled && cancelled->load(std::memory_order_acquire)))
        return out;
    QJniEnvironment env;
    auto jbytes = arrObj.object<jbyteArray>();
    const jsize len = env->GetArrayLength(jbytes);
    if (len < 4)
        return out;
    QByteArray raw(len, Qt::Uninitialized);
    env->GetByteArrayRegion(jbytes, 0, len, reinterpret_cast<jbyte *>(raw.data()));
    const auto *u = reinterpret_cast<const unsigned char *>(raw.constData());
    out.status = (int(u[0]) << 24) | (int(u[1]) << 16) | (int(u[2]) << 8) | int(u[3]);
    if (out.status >= 200 && out.status < 300 && len > 4)
        out.body = raw.mid(4);
    return out;
}

// Downloads an HLS (.m3u8) animated artwork loop via Android's native HTTPS
// bridge and concatenates its init + media segments into a local file so Qt's
// Vulkan-safe FFmpeg backend can play it with zero OpenSSL dependency.
QString downloadHlsToLocalCache(const QString &playlistUrlStr,
                                const QString &cacheId,
                                const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    const QString cacheDir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
        + QStringLiteral("/animated-art");
    QDir().mkpath(cacheDir);
    const QString safeId = QString::fromLatin1(
        QCryptographicHash::hash((cacheId + QStringLiteral("-v2")).toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString mp4Path = cacheDir + QLatin1Char('/') + safeId + QStringLiteral(".mp4");
    const QString tsPath = cacheDir + QLatin1Char('/') + safeId + QStringLiteral(".ts");
    if (QFileInfo::exists(mp4Path) && QFileInfo(mp4Path).size() > 4096)
        return QUrl::fromLocalFile(mp4Path).toString();
    if (QFileInfo::exists(tsPath) && QFileInfo(tsPath).size() > 4096)
        return QUrl::fromLocalFile(tsPath).toString();

    QUrl mediaUrl(playlistUrlStr);
    auto resp = androidHttpGetRaw(mediaUrl, QStringLiteral("application/vnd.apple.mpegurl,*/*"),
                                  1024 * 1024, cancelled);
    if (resp.status < 200 || resp.status >= 300 || resp.body.isEmpty())
        return {};

    QString text = QString::fromUtf8(resp.body);
    // If master playlist, pick best AVC1 (H.264) variant (or highest bandwidth fallback).
    if (text.contains(QStringLiteral("#EXT-X-STREAM-INF"))) {
        const QStringList lines = text.split(QLatin1Char('\n'));
        QString bestAvcUri;
        qint64 bestAvcBw = -1;
        QString bestAnyUri;
        qint64 bestAnyBw = -1;
        static const QRegularExpression bwRe(QStringLiteral("BANDWIDTH=(\\d+)"));
        for (int i = 0; i < lines.size(); ++i) {
            const QString line = lines[i].trimmed();
            if (!line.startsWith(QStringLiteral("#EXT-X-STREAM-INF:")))
                continue;
            QString nextUri;
            for (int j = i + 1; j < lines.size(); ++j) {
                const QString cand = lines[j].trimmed();
                if (!cand.isEmpty() && !cand.startsWith(QLatin1Char('#'))) {
                    nextUri = cand;
                    break;
                }
            }
            if (nextUri.isEmpty())
                continue;
            const auto bm = bwRe.match(line);
            const qint64 bw = bm.hasMatch() ? bm.captured(1).toLongLong() : 0;
            const bool isAvc = line.contains(QStringLiteral("avc1"), Qt::CaseInsensitive);
            static const QRegularExpression resRe(QStringLiteral("RESOLUTION=(\\d+)x(\\d+)"));
            const auto rm = resRe.match(line);
            if (rm.hasMatch() && rm.captured(1).toInt() > 960)
                continue; // keep the download small enough for mobile
            if (isAvc && bw > bestAvcBw) {
                bestAvcBw = bw;
                bestAvcUri = nextUri;
            }
            if (bw > bestAnyBw) {
                bestAnyBw = bw;
                bestAnyUri = nextUri;
            }
        }
        const QString chosen = !bestAvcUri.isEmpty() ? bestAvcUri : bestAnyUri;
        if (chosen.isEmpty())
            return {};
        mediaUrl = mediaUrl.resolved(QUrl(chosen));
        resp = androidHttpGetRaw(mediaUrl, QStringLiteral("application/vnd.apple.mpegurl,*/*"),
                                 1024 * 1024, cancelled);
        if (resp.status < 200 || resp.status >= 300 || resp.body.isEmpty())
            return {};
        text = QString::fromUtf8(resp.body);
    }

    QString initUri;
    QStringList segUris;
    static const QRegularExpression mapRe(QStringLiteral("URI=\"([^\"]+)\""));
    for (const QString &rawLine : text.split(QLatin1Char('\n'))) {
        const QString line = rawLine.trimmed();
        if (line.isEmpty())
            continue;
        if (line.startsWith(QStringLiteral("#EXT-X-MAP:"))) {
            const auto m = mapRe.match(line);
            if (m.hasMatch())
                initUri = m.captured(1);
        } else if (!line.startsWith(QLatin1Char('#'))) {
            segUris.append(line);
        }
    }
    if (segUris.isEmpty())
        return {};

    const bool isMp4 = !initUri.isEmpty()
        || segUris.first().contains(QStringLiteral(".mp4"), Qt::CaseInsensitive)
        || segUris.first().contains(QStringLiteral(".m4s"), Qt::CaseInsensitive);
    const QString outPath = isMp4 ? mp4Path : tsPath;
    const QString tmpPath = outPath + QStringLiteral(".tmp");
    QFile outFile(tmpPath);
    if (!outFile.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return {};

    auto appendUrl = [&](const QUrl &u) -> bool {
        const auto seg = androidHttpGetRaw(u, QStringLiteral("*/*"), 12 * 1024 * 1024, cancelled);
        if (seg.status < 200 || seg.status >= 300 || seg.body.isEmpty())
            return false;
        return outFile.write(seg.body) == seg.body.size();
    };

    bool ok = true;
    // Apple serves a single fMP4 file addressed via #EXT-X-BYTERANGE, so the
    // init map and every segment point to the same URL. Download each distinct
    // URL only once, in order; the byte ranges tile the file contiguously.
    QList<QUrl> urls;
    auto addUnique = [&](const QString &u) {
        const QUrl r = mediaUrl.resolved(QUrl(u));
        if (!urls.contains(r))
            urls.append(r);
    };
    if (!initUri.isEmpty())
        addUnique(initUri);
    const int maxSegs = std::min<int>(segUris.size(), 12);
    for (int i = 0; i < maxSegs; ++i)
        addUnique(segUris[i]);
    for (const QUrl &u : urls) {
        if (cancelled && cancelled->load(std::memory_order_acquire)) {
            ok = false;
            break;
        }
        if (!(ok = appendUrl(u)))
            break;
    }
    outFile.close();
    if (!ok || QFileInfo(tmpPath).size() < 4096) {
        QFile::remove(tmpPath);
        return {};
    }
    QFile::remove(outPath);
    if (!QFile::rename(tmpPath, outPath)) {
        QFile::remove(tmpPath);
        return {};
    }
    return QUrl::fromLocalFile(outPath).toString();
}
#endif

HttpJsonResult httpGetJson(const QUrl &url, const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    HttpJsonResult out;
    if (!url.isValid() || (cancelled && cancelled->load(std::memory_order_acquire)))
        return out;

#ifdef Q_OS_ANDROID
    const auto raw = androidHttpGetRaw(url, QStringLiteral("application/json"), 2 * 1024 * 1024, cancelled);
    out.status = raw.status;
    if (out.status >= 200 && out.status < 300 && !raw.body.isEmpty()) {
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(raw.body, &err);
        if (err.error == QJsonParseError::NoError && doc.isObject())
            out.object = doc.object();
    }
    return out;
#else
    QNetworkAccessManager nam;
    nam.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", kUserAgent);
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(kRequestTimeoutMs);

    QNetworkReply *reply = nam.get(req);
    QEventLoop loop;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    if (!reply->isFinished())
        loop.exec();

    const QVariant statusAttr = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute);
    out.status = statusAttr.isValid() ? statusAttr.toInt() : 0;
    if (reply->error() == QNetworkReply::NoError && out.status >= 200 && out.status < 300) {
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(reply->readAll(), &err);
        if (err.error == QJsonParseError::NoError && doc.isObject())
            out.object = doc.object();
    }
    reply->deleteLater();
    return out;
#endif
}

QString resolveAlbumId(const QString &title,
                       const QString &artist,
                       const QString &album,
                       double durationSec,
                       const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    QStringList parts;
    if (!title.isEmpty())
        parts.append(title);
    if (!artist.isEmpty())
        parts.append(artist);
    const QString term = parts.join(QLatin1Char(' '));
    if (term.isEmpty())
        return {};

    QString bestAlbumId;
    double bestScore = -1.0;

    for (const QString &sf : storefronts()) {
        if (cancelled && cancelled->load(std::memory_order_acquire))
            return {};
        QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/search"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("term"), term);
        q.addQueryItem(QStringLiteral("types"), QStringLiteral("songs"));
        q.addQueryItem(QStringLiteral("storefront"), sf);
        q.addQueryItem(QStringLiteral("limit"), QStringLiteral("25"));
        url.setQuery(q);

        const HttpJsonResult res = httpGetJson(url, cancelled);
        if (res.status != 200)
            continue;
        const QJsonArray rows = res.object
            .value(QStringLiteral("results")).toObject()
            .value(QStringLiteral("songs")).toObject()
            .value(QStringLiteral("data")).toArray();

        for (const QJsonValue &v : rows) {
            const QJsonObject attrs = v.toObject().value(QStringLiteral("attributes")).toObject();
            const QString albumId = albumIdFromUrl(attrs.value(QStringLiteral("url")).toString());
            if (albumId.isEmpty())
                continue;
            const double tScore = matchTitle(attrs.value(QStringLiteral("name")).toString(), title);
            if (tScore < 2.0)
                continue;
            const double aScore = matchArtist(attrs.value(QStringLiteral("artistName")).toString(), artist);
            if (!artist.isEmpty() && aScore == 0.0)
                continue;

            double score = tScore + aScore;
            if (!album.isEmpty() && matchTitle(attrs.value(QStringLiteral("albumName")).toString(), album) > 0.0)
                score += 1.5;
            const double durMs = attrs.value(QStringLiteral("durationInMillis")).toDouble(0.0);
            if (durationSec > 0.0 && durMs > 0.0) {
                const double delta = std::abs(durMs / 1000.0 - durationSec);
                if (delta > 10.0)
                    continue;
                score += std::max(0.0, 2.5 - delta / 4.0);
            }
            if (score > bestScore) {
                bestScore = score;
                bestAlbumId = albumId;
            }
        }
        if (bestScore >= 9.0)
            break;
    }
    return bestAlbumId;
}

} // namespace

AnimatedArtProvider::AnimatedArtProvider(QObject *parent)
    : QObject(parent)
    , m_cache(std::make_shared<SharedCache>())
{
}

AnimatedArtProvider::~AnimatedArtProvider()
{
    cancelActive(true);
}

void AnimatedArtProvider::cancelActive(bool waitForAll)
{
    if (m_activeCancelled) {
        m_activeCancelled->store(true, std::memory_order_release);
        m_activeCancelled.reset();
    }
    if (waitForAll) {
        const auto threads = m_liveThreads;
        m_liveThreads.clear();
        for (QThread *t : threads) {
            if (!t)
                continue;
            t->disconnect(this);
            t->wait(2000);
            delete t;
        }
    }
}

void AnimatedArtProvider::clear()
{
    cancelActive(false);
    ++m_nextRequestId;
    m_lastRequestKey.clear();
    if (!m_videoUrl.isEmpty() || !m_activeAspect.isEmpty()) {
        m_videoUrl.clear();
        m_activeAspect.clear();
        emit artChanged();
    }
}

void AnimatedArtProvider::applyResult(quint64 reqId, const QString &url, const QString &aspect)
{
    if (reqId != m_nextRequestId)
        return;
    const QString nextAspect = url.isEmpty() ? QString() : aspect;
    if (url != m_videoUrl || nextAspect != m_activeAspect) {
        m_videoUrl = url;
        m_activeAspect = nextAspect;
        emit artChanged();
    }
}

void AnimatedArtProvider::request(const QString &title,
                                  const QString &artist,
                                  const QString &album,
                                  double durationSeconds,
                                  const QString &aspectRaw,
                                  bool enabled)
{
    const QString cleanTitle = title.trimmed();
    const QString cleanArtist = artist.trimmed();
    const QString cleanAlbum = album.trimmed();
    const QString aspect = (aspectRaw == QLatin1String("tall"))
        ? QStringLiteral("tall")
        : QStringLiteral("square");

    qInfo() << "[animated-art] request title=" << cleanTitle << "artist=" << cleanArtist
            << "album=" << cleanAlbum << "dur=" << durationSeconds << "aspect=" << aspect
            << "enabled=" << enabled;
    if (!enabled || cleanTitle.isEmpty() || cleanTitle == QLatin1String("No song playing")
        || cleanTitle == QLatin1String("Enable Notification Access")) {
        clear();
        return;
    }

    const QString key = aspect + QLatin1Char('\x1f') + cleanTitle + QLatin1Char('\x1f')
        + cleanArtist + QLatin1Char('\x1f') + cleanAlbum;
    if (key == m_lastRequestKey)
        return;

    m_lastRequestKey = key;
    cancelActive(false);
    const quint64 reqId = ++m_nextRequestId;

    const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
    {
        QMutexLocker lock(&m_cache->mutex);
        const auto it = m_cache->trackCache.constFind(key);
        if (it != m_cache->trackCache.constEnd() && it->expiresAtMs > nowMs) {
            const QString cachedUrl = it->url;
            lock.unlock();
            applyResult(reqId, cachedUrl, aspect);
            return;
        }
    }

    if (!m_videoUrl.isEmpty() || !m_activeAspect.isEmpty()) {
        m_videoUrl.clear();
        m_activeAspect.clear();
        emit artChanged();
    }

    auto cancelled = std::make_shared<std::atomic<bool>>(false);
    m_activeCancelled = cancelled;
    auto cache = m_cache;
    QPointer<AnimatedArtProvider> self(this);

    QThread *worker = QThread::create([self, reqId, key, cleanTitle, cleanArtist, cleanAlbum, durationSeconds, aspect, cancelled, cache]() {
        const qint64 tNow = QDateTime::currentMSecsSinceEpoch();
        auto deliver = [&](const QString &url) {
            if (cancelled->load(std::memory_order_acquire) || !self)
                return;
            QMetaObject::invokeMethod(self.data(), [self, reqId, url, aspect]() {
                if (self)
                    self->applyResult(reqId, url, aspect);
            }, Qt::QueuedConnection);
        };

        const QString albumId = resolveAlbumId(cleanTitle, cleanArtist, cleanAlbum, durationSeconds, cancelled);
        if (cancelled->load(std::memory_order_acquire))
            return;
        if (albumId.isEmpty())
            qInfo() << "[animated-art] no album match for" << cleanTitle << cleanArtist;
        if (albumId.isEmpty()) {
            QMutexLocker lock(&cache->mutex);
            cache->trackCache.insert(key, {QString(), tNow + kCacheTtlMs});
            lock.unlock();
            deliver({});
            return;
        }

        const QString cacheId = albumId + QLatin1Char('-') + aspect;
        {
            QMutexLocker lock(&cache->mutex);
            if (cache->negativeCache.contains(cacheId)) {
                cache->trackCache.insert(key, {QString(), tNow + kCacheTtlMs});
                lock.unlock();
                deliver({});
                return;
            }
            const auto it = cache->urlCache.constFind(cacheId);
            if (it != cache->urlCache.constEnd() && it->expiresAtMs > tNow) {
                const QString existing = it->url;
                cache->trackCache.insert(key, {existing, it->expiresAtMs});
                lock.unlock();
                deliver(existing);
                return;
            }
        }

        QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/animatedart"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("album"), albumId);
        q.addQueryItem(QStringLiteral("quality"), QStringLiteral("high"));
        q.addQueryItem(QStringLiteral("aspect"), aspect);
        url.setQuery(q);

        const HttpJsonResult res = httpGetJson(url, cancelled);
        if (cancelled->load(std::memory_order_acquire))
            return;
        qInfo() << "[animated-art] animatedart status" << res.status << "album" << albumId
                << "hasMotion" << res.object.value(QStringLiteral("hasMotion")).toBool(false);

        QString videoUrl;
        bool missing = false;
        if (res.status == 404) {
            missing = true;
        } else if (res.status == 200) {
            if (res.object.value(QStringLiteral("hasMotion")).isBool()
                && !res.object.value(QStringLiteral("hasMotion")).toBool()) {
                missing = true;
            } else if (res.object.value(QStringLiteral("hasMotion")).toBool(false)) {
                const QString candidate = res.object.value(QStringLiteral("video")).toString().trimmed();
                const QUrl parsed(candidate);
                if (parsed.isValid() && parsed.scheme() == QLatin1String("https")
                    && parsed.userName().isEmpty() && parsed.password().isEmpty()) {
#ifdef Q_OS_ANDROID
                    videoUrl = downloadHlsToLocalCache(parsed.toString(), cacheId, cancelled);
                    if (videoUrl.isEmpty())
                        qWarning() << "[animated-art] HLS download failed for" << parsed.toString();
#else
                    videoUrl = parsed.toString();
#endif
                }
            }
        }

        {
            QMutexLocker lock(&cache->mutex);
            if (missing)
                cache->negativeCache.insert(cacheId);
            if (!videoUrl.isEmpty())
                cache->urlCache.insert(cacheId, {videoUrl, tNow + kCacheTtlMs});
            if (!videoUrl.isEmpty() || missing)
                cache->trackCache.insert(key, {videoUrl, tNow + kCacheTtlMs});
        }

        if (!videoUrl.isEmpty())
            qInfo() << "[animated-art] resolved" << aspect << "for" << cleanTitle << "->" << videoUrl;
        deliver(videoUrl);
    });

    m_liveThreads.append(worker);
    connect(worker, &QThread::finished, this, [this, worker]() {
        m_liveThreads.removeAll(worker);
        worker->deleteLater();
    });
    worker->start();
}
