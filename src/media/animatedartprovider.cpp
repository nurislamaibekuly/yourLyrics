#include "animatedartprovider.h"
#include "catalogsearch.h"
#include "songfiles.h"

#ifdef HAVE_QT_MULTIMEDIA
#include <QMediaPlayer>
#include <QVideoFrame>
#include <QVideoSink>
#endif
#include <QImage>
#include <QImageReader>
#include <QSaveFile>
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
constexpr const char *kUserAgent = "yourLyrics/0.7.2";
constexpr int kRequestTimeoutMs = 15000;
constexpr qint64 kCacheTtlMs = 14LL * 24 * 60 * 60 * 1000;
constexpr qint64 kNegativeCacheTtlMs = 24LL * 60 * 60 * 1000;
constexpr qint64 kMaxDiskCacheBytes = 250LL * 1024 * 1024;

QString animatedArtCacheDir()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
        + QStringLiteral("/animated-art");
    QDir().mkpath(dir);
    return dir;
}

void pruneDiskCache(const QString &cacheDir)
{
    QDir dir(cacheDir);
    const QFileInfoList files = dir.entryInfoList(
        {QStringLiteral("*.mp4"), QStringLiteral("*.ts")},
        QDir::Files, QDir::Time); // newest first
    qint64 total = 0;
    for (const QFileInfo &fi : files) {
        total += fi.size();
        if (total > kMaxDiskCacheBytes)
            QFile::remove(fi.absoluteFilePath());
    }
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
    // Normalize Persian/Arabic Yeh & Kaf variants for search matching only.
    out.replace(QChar(0x06CC), QChar(0x064A));
    out.replace(QChar(0x06A9), QChar(0x0643));
    out.replace(QLatin1Char('&'), QStringLiteral(" and "));
    static const QRegularExpression nonWordRe(QStringLiteral("[^\\p{L}\\p{N}]+"),
        QRegularExpression::UseUnicodePropertiesOption);
    out.replace(nonWordRe, QStringLiteral(" "));
    return out.trimmed();
}

constexpr int kCacheSchemaVersion = 3;

QString coreTitle(const QString &value)
{
    static const QRegularExpression parenSuffixRe(
        QStringLiteral(R"(\s*[\(\[](?:[^)\]]*\b(?:feat|ft|featuring|with|remaster(?:ed)?|explicit|clean|deluxe|version|edit|bonus|anniversary|radio|single)\b[^)\]]*)[\)\]])"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression dashSuffixRe(
        QStringLiteral(R"(\s+[-–—]\s+(?:remaster(?:ed)?|explicit|clean|deluxe|bonus|single|radio|album).*$)"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression featRe(QStringLiteral("\\b(?:feat|ft|featuring|with)\\b.*$"));
    QString raw = value;
    raw.remove(parenSuffixRe);
    raw.remove(dashSuffixRe);
    QString s = normalizeName(raw);
    s.remove(featRe);
    return s.trimmed();
}

QStringList splitArtists(const QString &value)
{
    static const QRegularExpression sepRe(
        QStringLiteral(R"(\s*(?:,|&|;|/|\bfeat\.?|\bft\.?|\bfeaturing|\bwith|\band\b|\bx\b)\s*)"),
        QRegularExpression::CaseInsensitiveOption);
    const QStringList rawParts = value.split(sepRe, Qt::SkipEmptyParts);
    QStringList out;
    out.reserve(rawParts.size());
    for (const QString &p : rawParts) {
        const QString n = normalizeName(p);
        if (!n.isEmpty() && !out.contains(n))
            out.append(n);
    }
    return out;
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
        return 3.5;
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
        return 2.0;

    const QStringList leftParts = splitArtists(candidate);
    const QStringList rightParts = splitArtists(query);
    if (!leftParts.isEmpty() && !rightParts.isEmpty()) {
        if (leftParts.first() == rightParts.first())
            return 2.5;
        for (const QString &lp : leftParts) {
            for (const QString &rp : rightParts) {
                if (lp == rp)
                    return 2.0;
                if (lp.size() >= 4 && rp.size() >= 4 && (lp.contains(rp) || rp.contains(lp)))
                    return 1.5;
            }
        }
    }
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
    // Prefer the US catalog first: Apple Music's US storefront has the broadest
    // animated artwork coverage and matches the backend's default storefront.
    // Still include the user's system storefront for regional-only releases.
    QStringList out{QStringLiteral("us")};
    const QString cc = QLocale::territoryToCode(QLocale::system().territory()).toLower();
    static const QRegularExpression twoLetter(QStringLiteral("^[a-z]{2}$"));
    if (twoLetter.match(cc).hasMatch() && !out.contains(cc))
        out.append(cc);
    return out;
}

struct HttpJsonResult {
    int status = 0;
    QJsonObject object;
};

struct HttpRawResult {
    int status = 0;
    QByteArray body;
};

#ifdef Q_OS_ANDROID
HttpRawResult httpGetRaw(const QUrl &url, const QString &accept, int maxBytes,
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
#else
HttpRawResult httpGetRaw(const QUrl &url, const QString &accept, int maxBytes,
                         const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    HttpRawResult out;
    if (!url.isValid() || (cancelled && cancelled->load(std::memory_order_acquire)))
        return out;

    QNetworkAccessManager nam;
    nam.setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    QNetworkRequest req(url);
    req.setRawHeader("User-Agent", kUserAgent);
    req.setRawHeader("Accept", accept.toUtf8());
    req.setTransferTimeout(kRequestTimeoutMs);

    QNetworkReply *reply = nam.get(req);
    QEventLoop loop;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    if (!reply->isFinished())
        loop.exec();

    const QVariant statusAttr = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute);
    out.status = statusAttr.isValid() ? statusAttr.toInt() : 0;
    if (reply->error() == QNetworkReply::NoError && out.status >= 200 && out.status < 300) {
        QByteArray data = reply->readAll();
        if (maxBytes <= 0 || data.size() <= maxBytes)
            out.body = std::move(data);
    }
    reply->deleteLater();
    return out;
}
#endif

// Downloads an HLS (.m3u8) animated artwork loop and concatenates its init +
// media segments into a local cached .mp4/.ts file for instant offline replay
// across all platforms (and zero OpenSSL dependency on Android).
QString downloadHlsToLocalCache(const QString &playlistUrlStr,
                                const QString &cacheId,
                                const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    const QString cacheDir = animatedArtCacheDir();
    const QString safeId = QString::fromLatin1(
        QCryptographicHash::hash((cacheId + QStringLiteral("-v2")).toUtf8(), QCryptographicHash::Sha1).toHex());
    const QString mp4Path = cacheDir + QLatin1Char('/') + safeId + QStringLiteral(".mp4");
    const QString tsPath = cacheDir + QLatin1Char('/') + safeId + QStringLiteral(".ts");
    if (QFileInfo::exists(mp4Path) && QFileInfo(mp4Path).size() > 4096)
        return QUrl::fromLocalFile(mp4Path).toString();
    if (QFileInfo::exists(tsPath) && QFileInfo(tsPath).size() > 4096)
        return QUrl::fromLocalFile(tsPath).toString();

    QUrl mediaUrl(playlistUrlStr);
    auto resp = httpGetRaw(mediaUrl, QStringLiteral("application/vnd.apple.mpegurl,*/*"),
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
        QString fallbackAvcUri;
        int fallbackAvcW = 999999;
        QString fallbackAnyUri;
        int fallbackAnyW = 999999;
        static const QRegularExpression bwRe(QStringLiteral("BANDWIDTH=(\\d+)"));
        static const QRegularExpression resRe(QStringLiteral("RESOLUTION=(\\d+)x(\\d+)"));
#ifdef Q_OS_ANDROID
        constexpr int kMaxWidth = 960;
#else
        constexpr int kMaxWidth = 1920;
#endif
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
            const auto rm = resRe.match(line);
            const int resW = rm.hasMatch() ? rm.captured(1).toInt() : 0;
            if (resW > kMaxWidth) {
                if (isAvc && resW < fallbackAvcW) {
                    fallbackAvcW = resW;
                    fallbackAvcUri = nextUri;
                }
                if (resW < fallbackAnyW) {
                    fallbackAnyW = resW;
                    fallbackAnyUri = nextUri;
                }
                continue;
            }
            if (isAvc && bw > bestAvcBw) {
                bestAvcBw = bw;
                bestAvcUri = nextUri;
            }
            if (bw > bestAnyBw) {
                bestAnyBw = bw;
                bestAnyUri = nextUri;
            }
        }
        const QString chosen = !bestAvcUri.isEmpty() ? bestAvcUri
                             : !bestAnyUri.isEmpty() ? bestAnyUri
                             : !fallbackAvcUri.isEmpty() ? fallbackAvcUri
                             : fallbackAnyUri;
        if (chosen.isEmpty())
            return {};
        mediaUrl = mediaUrl.resolved(QUrl(chosen));
        resp = httpGetRaw(mediaUrl, QStringLiteral("application/vnd.apple.mpegurl,*/*"),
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
        const auto seg = httpGetRaw(u, QStringLiteral("*/*"), 24 * 1024 * 1024, cancelled);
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
    const int maxSegs = std::min<int>(segUris.size(), 16);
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
    pruneDiskCache(cacheDir);
    return QUrl::fromLocalFile(outPath).toString();
}

HttpJsonResult httpGetJson(const QUrl &url, const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    HttpJsonResult out;
    const auto raw = httpGetRaw(url, QStringLiteral("application/json"), 2 * 1024 * 1024, cancelled);
    out.status = raw.status;
    if (out.status >= 200 && out.status < 300 && !raw.body.isEmpty()) {
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(raw.body, &err);
        if (err.error == QJsonParseError::NoError && doc.isObject())
            out.object = doc.object();
    }
    return out;
}

struct AlbumCandidateResult {
    QStringList albumIds;
    QString matchedAlbumName;
};

AlbumCandidateResult resolveAlbumCandidates(const QString &title,
                                            const QString &artist,
                                            const QString &album,
                                            double durationSec,
                                            const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    const QStringList primaryArtist = splitArtists(artist);
    const QString searchArtist = !primaryArtist.isEmpty() ? primaryArtist.first() : artist;

    QHash<QString, double> scored;
    QString bestMatchedAlbum = album;
    double bestMatchedAlbumScore = -1.0;

    auto record = [&](const QString &albumId, double score, const QString &candAlbumName) {
        if (albumId.isEmpty() || score <= 0.0)
            return;
        auto it = scored.find(albumId);
        if (it == scored.end() || score > it.value())
            scored.insert(albumId, score);
        if (!candAlbumName.isEmpty() && score > bestMatchedAlbumScore) {
            bestMatchedAlbumScore = score;
            if (bestMatchedAlbum.isEmpty())
                bestMatchedAlbum = candAlbumName;
        }
    };

    const QStringList sfs = storefronts();

    // 1. Direct album search when album metadata is available.
    if (!album.isEmpty()) {
        QStringList albumTerms;
        albumTerms.append(album);
        if (!searchArtist.isEmpty())
            albumTerms.append(searchArtist);
        const QString albumTerm = albumTerms.join(QLatin1Char(' '));

        for (int sfIdx = 0; sfIdx < sfs.size(); ++sfIdx) {
            if (cancelled && cancelled->load(std::memory_order_acquire))
                return {};
            QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/search"));
            QUrlQuery q;
            q.addQueryItem(QStringLiteral("term"), albumTerm);
            q.addQueryItem(QStringLiteral("types"), QStringLiteral("albums"));
            q.addQueryItem(QStringLiteral("storefront"), sfs[sfIdx]);
            q.addQueryItem(QStringLiteral("limit"), QStringLiteral("15"));
            url.setQuery(q);

            const HttpJsonResult res = httpGetJson(url, cancelled);
            if (res.status != 200)
                continue;
            const QJsonArray rows = res.object
                .value(QStringLiteral("results")).toObject()
                .value(QStringLiteral("albums")).toObject()
                .value(QStringLiteral("data")).toArray();

            for (const QJsonValue &v : rows) {
                const QJsonObject item = v.toObject();
                const QJsonObject attrs = item.value(QStringLiteral("attributes")).toObject();
                QString albumId = item.value(QStringLiteral("id")).toString().trimmed();
                if (albumId.isEmpty())
                    albumId = albumIdFromUrl(attrs.value(QStringLiteral("url")).toString());
                if (albumId.isEmpty())
                    continue;
                const QString candAlb = attrs.value(QStringLiteral("name")).toString();
                const double albScore = matchTitle(candAlb, album);
                if (albScore < 2.0)
                    continue;
                const double aScore = matchArtist(attrs.value(QStringLiteral("artistName")).toString(), artist);
                if (!artist.isEmpty() && aScore == 0.0)
                    continue;
                const bool isSingle = attrs.value(QStringLiteral("isSingle")).toBool(false);
                const bool isCompilation = attrs.value(QStringLiteral("isCompilation")).toBool(false);
                const bool isExplicit = attrs.value(QStringLiteral("contentRating")).toString()
                    == QLatin1String("explicit");

                double score = 3.0 + albScore + aScore;
                if (isExplicit)
                    score += 0.35;
                if (isSingle)
                    score -= 1.0;
                if (isCompilation)
                    score -= 1.5;
                if (sfIdx == 0)
                    score += 0.25;
                record(albumId, score, candAlb);
            }
            if (!scored.isEmpty() && sfIdx == 0)
                break;
        }
    }

    // 2. Song search — resolves tracks without album metadata and adds any album
    // editions containing this exact track.
    QStringList parts;
    if (!title.isEmpty())
        parts.append(title);
    if (!searchArtist.isEmpty())
        parts.append(searchArtist);
    const QString term = parts.join(QLatin1Char(' '));

    if (!term.isEmpty()) {
        for (int sfIdx = 0; sfIdx < sfs.size(); ++sfIdx) {
            if (cancelled && cancelled->load(std::memory_order_acquire))
                return {};
            QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/search"));
            QUrlQuery q;
            q.addQueryItem(QStringLiteral("term"), term);
            q.addQueryItem(QStringLiteral("types"), QStringLiteral("songs"));
            q.addQueryItem(QStringLiteral("storefront"), sfs[sfIdx]);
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

                const QString candAlb = attrs.value(QStringLiteral("albumName")).toString();
                double score = tScore + aScore;
                if (!album.isEmpty()) {
                    const double albScore = matchTitle(candAlb, album);
                    if (albScore > 0.0)
                        score += 2.5 + albScore * 0.3;
                }
                if (attrs.value(QStringLiteral("contentRating")).toString() == QLatin1String("explicit"))
                    score += 0.35;
                const double durMs = attrs.value(QStringLiteral("durationInMillis")).toDouble(0.0);
                if (durationSec > 0.0 && durMs > 0.0) {
                    const double delta = std::abs(durMs / 1000.0 - durationSec);
                    if (delta > 25.0)
                        continue;
                    score += std::max(0.0, 2.5 - delta / 6.0);
                }
                if (sfIdx == 0)
                    score += 0.25;
                record(albumId, score, candAlb);
            }
            if (scored.size() >= 3 && sfIdx == 0)
                break;
        }
    }

    QList<QPair<QString, double>> ranked;
    ranked.reserve(scored.size());
    for (auto it = scored.constBegin(); it != scored.constEnd(); ++it)
        ranked.append({it.key(), it.value()});
    std::sort(ranked.begin(), ranked.end(), [](const auto &a, const auto &b) {
        return a.second > b.second;
    });

    AlbumCandidateResult out;
    out.matchedAlbumName = bestMatchedAlbum;
    const int cap = std::min<int>(ranked.size(), 6);
    out.albumIds.reserve(cap);
    for (int i = 0; i < cap; ++i)
        out.albumIds.append(ranked[i].first);
    return out;
}

// Apple Music / iTunes search endpoints often return only the "clean" edition of
// explicit albums (which lacks animated artwork), while the artist's full album
// catalog via iTunes /lookup includes both Explicit and Clean editions.
QStringList lookupSiblingAlbumsByArtist(const QString &artist,
                                        const QString &album,
                                        const QStringList &alreadyTried,
                                        const std::shared_ptr<std::atomic<bool>> &cancelled)
{
    if (artist.isEmpty() || album.isEmpty())
        return {};

    const QStringList primaryArtists = splitArtists(artist);
    const QString searchArtist = !primaryArtists.isEmpty() ? primaryArtists.first() : artist;

    // Step 1: resolve Apple Music artistId via public iTunes artist search (or album search).
    QString artistId;
    {
        QUrl url(QStringLiteral("https://itunes.apple.com/search"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("term"), searchArtist);
        q.addQueryItem(QStringLiteral("entity"), QStringLiteral("musicArtist"));
        q.addQueryItem(QStringLiteral("country"), QStringLiteral("us"));
        q.addQueryItem(QStringLiteral("limit"), QStringLiteral("10"));
        url.setQuery(q);

        const HttpJsonResult res = httpGetJson(url, cancelled);
        if (cancelled && cancelled->load(std::memory_order_acquire))
            return {};
        if (res.status == 200) {
            double bestScore = 0.0;
            const QJsonArray rows = res.object.value(QStringLiteral("results")).toArray();
            for (const QJsonValue &v : rows) {
                const QJsonObject o = v.toObject();
                const qint64 idNum = static_cast<qint64>(o.value(QStringLiteral("artistId")).toDouble(0));
                if (idNum <= 0)
                    continue;
                const double s = matchArtist(o.value(QStringLiteral("artistName")).toString(), searchArtist);
                if (s > bestScore) {
                    bestScore = s;
                    artistId = QString::number(idNum);
                }
            }
        }
    }
    if (artistId.isEmpty())
        return {};

    // Step 2: fetch the artist's album catalog and find all editions of this album,
    // ranking Explicit editions ahead of Clean/other editions.
    QUrl lookupUrl(QStringLiteral("https://itunes.apple.com/lookup"));
    QUrlQuery lq;
    lq.addQueryItem(QStringLiteral("id"), artistId);
    lq.addQueryItem(QStringLiteral("entity"), QStringLiteral("album"));
    lq.addQueryItem(QStringLiteral("country"), QStringLiteral("us"));
    lq.addQueryItem(QStringLiteral("limit"), QStringLiteral("200"));
    lookupUrl.setQuery(lq);

    const HttpJsonResult lookupRes = httpGetJson(lookupUrl, cancelled);
    if (cancelled && cancelled->load(std::memory_order_acquire))
        return {};
    if (lookupRes.status != 200)
        return {};

    QList<QPair<QString, double>> matches;
    const QJsonArray rows = lookupRes.object.value(QStringLiteral("results")).toArray();
    for (const QJsonValue &v : rows) {
        const QJsonObject o = v.toObject();
        if (o.value(QStringLiteral("wrapperType")).toString() != QLatin1String("collection"))
            continue;
        const qint64 cidNum = static_cast<qint64>(o.value(QStringLiteral("collectionId")).toDouble(0));
        if (cidNum <= 0)
            continue;
        const QString cid = QString::number(cidNum);
        if (alreadyTried.contains(cid))
            continue;
        const double albScore = matchTitle(o.value(QStringLiteral("collectionName")).toString(), album);
        if (albScore < 2.0)
            continue;

        double score = albScore;
        const QString explicitness = o.value(QStringLiteral("collectionExplicitness")).toString().toLower();
        if (explicitness == QLatin1String("explicit"))
            score += 2.0; // Apple Music attaches motion art to the primary Explicit edition first
        else if (explicitness == QLatin1String("cleaned"))
            score -= 0.5;
        matches.append({cid, score});
    }

    std::sort(matches.begin(), matches.end(), [](const auto &a, const auto &b) {
        return a.second > b.second;
    });

    QStringList out;
    const int cap = std::min<int>(matches.size(), 6);
    out.reserve(cap);
    for (int i = 0; i < cap; ++i)
        out.append(matches[i].first);
    return out;
}

bool isCachedUrlValid(const QString &urlStr)
{
    if (urlStr.isEmpty())
        return true; // negative entry
    if (urlStr.startsWith(QLatin1String("file://"))) {
        const QString path = QUrl(urlStr).toLocalFile();
        return QFileInfo::exists(path) && QFileInfo(path).size() > 4096;
    }
    return true;
}

} // namespace

AnimatedArtProvider::AnimatedArtProvider(QObject *parent)
    : QObject(parent)
    , m_cache(std::make_shared<SharedCache>())
{
    connect(this, &AnimatedArtProvider::artChanged, this, &AnimatedArtProvider::updateFrame);

    const QString indexPath = animatedArtCacheDir() + QStringLiteral("/index.json");
    QFile f(indexPath);
    if (f.open(QIODevice::ReadOnly)) {
        const QJsonDocument doc = QJsonDocument::fromJson(f.readAll());
        if (doc.isObject()) {
            const qint64 nowMs = QDateTime::currentMSecsSinceEpoch();
            const QJsonObject root = doc.object();
            const int schemaVer = root.value(QStringLiteral("v")).toInt(1);
            const QJsonObject tracks = root.value(QStringLiteral("tracks")).toObject();
            for (auto it = tracks.constBegin(); it != tracks.constEnd(); ++it) {
                const QJsonObject obj = it.value().toObject();
                const qint64 exp = static_cast<qint64>(obj.value(QStringLiteral("exp")).toDouble(0));
                const QString u = obj.value(QStringLiteral("url")).toString();
                if (schemaVer < kCacheSchemaVersion && u.isEmpty())
                    continue; // discard stale negative entries from older resolver
                if (exp > nowMs && isCachedUrlValid(u))
                    m_cache->trackCache.insert(it.key(), {u, exp});
            }
            const QJsonObject urls = root.value(QStringLiteral("urls")).toObject();
            for (auto it = urls.constBegin(); it != urls.constEnd(); ++it) {
                const QJsonObject obj = it.value().toObject();
                const qint64 exp = static_cast<qint64>(obj.value(QStringLiteral("exp")).toDouble(0));
                const QString u = obj.value(QStringLiteral("url")).toString();
                if (exp > nowMs && !u.isEmpty() && isCachedUrlValid(u))
                    m_cache->urlCache.insert(it.key(), {u, exp});
            }
            qInfo() << "[animated-art] loaded disk cache:" << m_cache->trackCache.size()
                    << "tracks," << m_cache->urlCache.size() << "videos";
        }
    }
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

void AnimatedArtProvider::setCustom(bool custom)
{
    if (m_custom == custom)
        return;
    m_custom = custom;
    emit customChanged();
}

void AnimatedArtProvider::setFrameUrl(const QString &url)
{
    if (url == m_frameUrl)
        return;
    m_frameUrl = url;
    emit frameChanged();
}

void AnimatedArtProvider::saveFrame(const QImage &image, const QString &path)
{
    if (image.isNull())
        return;
    // Centre-crop to the square the backdrop samples (tall loops are 3:4).
    const int side = std::min(image.width(), image.height());
    const QImage square = image.copy((image.width() - side) / 2, (image.height() - side) / 2, side, side)
                              .scaled(512, 512, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    QSaveFile out(path);
    if (out.open(QIODevice::WriteOnly) && square.save(&out, "PNG") && out.commit())
        setFrameUrl(QUrl::fromLocalFile(path).toString());
    else
        qWarning() << "[animated-art] could not save first frame to" << path;
}

void AnimatedArtProvider::updateFrame()
{
    if (m_videoUrl == m_frameSource)
        return;
    m_frameSource = m_videoUrl;
    if (m_frameGrabber) {
        m_frameGrabber->disconnect(this);
        m_frameGrabber->deleteLater();
        m_frameGrabber = nullptr;
    }

#ifdef HAVE_QT_MULTIMEDIA
    if (m_videoUrl.isEmpty()) {
        setFrameUrl(QString());
        return;
    }

    const QString framePath = animatedArtCacheDir() + QLatin1Char('/')
        + QString::fromLatin1(QCryptographicHash::hash(m_videoUrl.toUtf8(), QCryptographicHash::Sha1).toHex())
        + QStringLiteral("-frame.png");
    if (QFileInfo::exists(framePath)) {
        setFrameUrl(QUrl::fromLocalFile(framePath).toString());
        return;
    }
    setFrameUrl(QString());

    if (m_videoUrl.endsWith(QLatin1String(".gif")) || m_videoUrl.endsWith(QLatin1String(".webp"))) {
        saveFrame(QImageReader(QUrl(m_videoUrl).toLocalFile()).read(), framePath);
        return;
    }

    // No audio output is attached, so this decodes silently until the first frame.
    auto *player = new QMediaPlayer(this);
    auto *sink = new QVideoSink(player);
    player->setVideoSink(sink);
    m_frameGrabber = player;

    auto finish = [this, player]() {
        if (m_frameGrabber != player)
            return;
        m_frameGrabber = nullptr;
        player->stop();
        player->deleteLater();
    };
    connect(sink, &QVideoSink::videoFrameChanged, this,
            [this, player, framePath, finish](const QVideoFrame &frame) {
        if (m_frameGrabber != player || !frame.isValid())
            return;
        const QImage image = frame.toImage();
        if (image.isNull())
            return;
        saveFrame(image, framePath);
        finish();
    });
    connect(player, &QMediaPlayer::errorOccurred, this,
            [finish](QMediaPlayer::Error, const QString &message) {
        qWarning() << "[animated-art] first frame failed:" << message;
        finish();
    });
    player->setSource(QUrl(m_videoUrl));
    player->play();
#endif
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
    if (cleanTitle.isEmpty() || cleanTitle == QLatin1String("No song playing")
        || cleanTitle == QLatin1String("Enable Notification Access")) {
        clear();
        setCustom(false);
        return;
    }

    const QString own = SongFiles::path(QStringLiteral("animated"), cleanTitle, cleanArtist);
    if (!own.isEmpty()) {
        const QString ownKey = aspect + QLatin1Char('\x1f') + own;
        if (ownKey != m_lastRequestKey) {
            m_lastRequestKey = ownKey;
            cancelActive(false);
            applyResult(++m_nextRequestId, QUrl::fromLocalFile(own).toString(), aspect);
        }
        setCustom(true);
        return;
    }
    // Their own still cover isn't hidden behind the album's animated one.
    if (!enabled || !SongFiles::path(QStringLiteral("artwork"), cleanTitle, cleanArtist).isEmpty()) {
        clear();
        setCustom(false);
        return;
    }
    setCustom(false);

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
        if (it != m_cache->trackCache.constEnd() && it->expiresAtMs > nowMs && isCachedUrlValid(it->url)) {
            const QString cachedUrl = it->url;
            lock.unlock();
            qInfo() << "[animated-art] cache hit for" << cleanTitle << "->" << cachedUrl;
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
        auto deliver = [&](const QString &url, const QString &resolvedAspect) {
            if (cancelled->load(std::memory_order_acquire) || !self)
                return;
            QMetaObject::invokeMethod(self.data(), [self, reqId, url, resolvedAspect]() {
                if (self)
                    self->applyResult(reqId, url, resolvedAspect);
            }, Qt::QueuedConnection);
        };

        auto saveIndexLocked = [&]() {
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            QJsonObject tracks;
            for (auto it = cache->trackCache.constBegin(); it != cache->trackCache.constEnd(); ++it) {
                if (it->expiresAtMs > now && isCachedUrlValid(it->url)) {
                    QJsonObject o;
                    o.insert(QStringLiteral("url"), it->url);
                    o.insert(QStringLiteral("exp"), static_cast<double>(it->expiresAtMs));
                    tracks.insert(it.key(), o);
                }
            }
            QJsonObject urls;
            for (auto it = cache->urlCache.constBegin(); it != cache->urlCache.constEnd(); ++it) {
                if (it->expiresAtMs > now && !it->url.isEmpty() && isCachedUrlValid(it->url)) {
                    QJsonObject o;
                    o.insert(QStringLiteral("url"), it->url);
                    o.insert(QStringLiteral("exp"), static_cast<double>(it->expiresAtMs));
                    urls.insert(it.key(), o);
                }
            }
            QJsonObject root;
            root.insert(QStringLiteral("v"), kCacheSchemaVersion);
            root.insert(QStringLiteral("tracks"), tracks);
            root.insert(QStringLiteral("urls"), urls);
            const QString indexPath = animatedArtCacheDir() + QStringLiteral("/index.json");
            const QString tmpPath = indexPath + QStringLiteral(".tmp");
            QFile out(tmpPath);
            if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
                out.write(QJsonDocument(root).toJson(QJsonDocument::Compact));
                out.close();
                QFile::remove(indexPath);
                QFile::rename(tmpPath, indexPath);
            }
        };

        const AlbumCandidateResult searchRes = resolveAlbumCandidates(cleanTitle, cleanArtist, cleanAlbum, durationSeconds, cancelled);
        if (cancelled->load(std::memory_order_acquire))
            return;
        QStringList candidates = searchRes.albumIds;
        const QString resolvedAlbumName = !cleanAlbum.isEmpty() ? cleanAlbum : searchRes.matchedAlbumName;

        // Try each candidate album edition for the requested aspect. If initial search
        // results (which often return clean-only editions) have no motion art, expand
        // with sibling editions from the artist's full iTunes catalog before falling back
        // from tall -> square.
        QString videoUrl;
        QString resolvedAspect = aspect;
        bool allDefinitiveMissing = true;

        auto probeCandidates = [&](const QStringList &ids, const QString &tryAspect, int maxCount) {
            const int limit = std::min<int>(ids.size(), maxCount);
            for (int ci = 0; ci < limit; ++ci) {
                if (cancelled->load(std::memory_order_acquire))
                    return;
                const QString &albumId = ids[ci];
                const QString cacheId = albumId + QLatin1Char('-') + tryAspect;

                {
                    QMutexLocker lock(&cache->mutex);
                    if (cache->negativeCache.contains(cacheId))
                        continue;
                    const auto it = cache->urlCache.constFind(cacheId);
                    if (it != cache->urlCache.constEnd() && it->expiresAtMs > tNow && isCachedUrlValid(it->url)) {
                        videoUrl = it->url;
                        resolvedAspect = tryAspect;
                        cache->trackCache.insert(key, {videoUrl, it->expiresAtMs});
                        saveIndexLocked();
                        return;
                    }
                }

                QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/animatedart"));
                QUrlQuery q;
                q.addQueryItem(QStringLiteral("album"), albumId);
                q.addQueryItem(QStringLiteral("quality"), QStringLiteral("high"));
                q.addQueryItem(QStringLiteral("aspect"), tryAspect);
                url.setQuery(q);

                const HttpJsonResult res = httpGetJson(url, cancelled);
                if (cancelled->load(std::memory_order_acquire))
                    return;
                // The service answers with "video_url"; it used to send "hasMotion" and "video".
                QString candidate = res.object.value(QStringLiteral("video_url")).toString().trimmed();
                if (candidate.isEmpty())
                    candidate = res.object.value(QStringLiteral("video")).toString().trimmed();
                qInfo() << "[animated-art] animatedart status" << res.status << "album" << albumId
                        << "aspect" << tryAspect << "video" << !candidate.isEmpty();

                bool missing = false;
                if (res.status == 404) {
                    missing = true;
                } else if (res.status == 200) {
                    if (candidate.isEmpty()
                        && res.object.value(QStringLiteral("hasMotion")).isBool()
                        && !res.object.value(QStringLiteral("hasMotion")).toBool()) {
                        missing = true;
                    } else if (!candidate.isEmpty()) {
                        const QUrl parsed(candidate);
                        if (parsed.isValid() && parsed.scheme() == QLatin1String("https")
                            && parsed.userName().isEmpty() && parsed.password().isEmpty()) {
                            videoUrl = downloadHlsToLocalCache(parsed.toString(), cacheId, cancelled);
                            if (videoUrl.isEmpty()) {
                                qWarning() << "[animated-art] HLS local cache failed for" << parsed.toString();
#ifndef Q_OS_ANDROID
                                videoUrl = parsed.toString();
#endif
                            }
                        }
                    } else {
                        qWarning() << "[animated-art] unexpected answer, fields:" << res.object.keys();
                        allDefinitiveMissing = false;
                    }
                } else {
                    allDefinitiveMissing = false;
                }

                if (!videoUrl.isEmpty()) {
                    resolvedAspect = tryAspect;
                    QMutexLocker lock(&cache->mutex);
                    cache->urlCache.insert(cacheId, {videoUrl, tNow + kCacheTtlMs});
                    cache->trackCache.insert(key, {videoUrl, tNow + kCacheTtlMs});
                    saveIndexLocked();
                    return;
                }
                if (missing) {
                    QMutexLocker lock(&cache->mutex);
                    cache->negativeCache.insert(cacheId);
                }
            }
        };

        probeCandidates(candidates, aspect, candidates.size());

        // Sibling edition expansion: Apple search often hides Explicit editions in favor of Clean.
        if (videoUrl.isEmpty() && !cancelled->load(std::memory_order_acquire)
            && !cleanArtist.isEmpty() && !resolvedAlbumName.isEmpty()) {
            const QStringList siblings = lookupSiblingAlbumsByArtist(cleanArtist, resolvedAlbumName, candidates, cancelled);
            if (!siblings.isEmpty()) {
                qInfo() << "[animated-art] trying sibling editions for" << resolvedAlbumName << ":" << siblings;
                probeCandidates(siblings, aspect, siblings.size());
                for (const QString &s : siblings)
                    candidates.prepend(s); // prioritize Explicit siblings for square fallback too
            }
        }

        // Tall -> square fallback for albums that only publish 1:1 animated artwork.
        if (videoUrl.isEmpty() && !cancelled->load(std::memory_order_acquire)
            && aspect == QLatin1String("tall") && !candidates.isEmpty()) {
            probeCandidates(candidates, QStringLiteral("square"), 4);
        }

        if (cancelled->load(std::memory_order_acquire))
            return;

        if (candidates.isEmpty())
            qInfo() << "[animated-art] no album match for" << cleanTitle << cleanArtist;

        if (videoUrl.isEmpty() && allDefinitiveMissing) {
            QMutexLocker lock(&cache->mutex);
            cache->trackCache.insert(key, {QString(), tNow + kNegativeCacheTtlMs});
            saveIndexLocked();
        }

        if (!videoUrl.isEmpty())
            qInfo() << "[animated-art] resolved" << resolvedAspect << "for" << cleanTitle << "->" << videoUrl;
        deliver(videoUrl, resolvedAspect);
    });

    m_liveThreads.append(worker);
    connect(worker, &QThread::finished, this, [this, worker]() {
        m_liveThreads.removeAll(worker);
        worker->deleteLater();
    });
    worker->start();
}

namespace Catalog {

QList<Album> findAlbums(int step, const QString &title, const QString &artist, const QString &album,
                        double durationSeconds, bool *answered, const Cancelled &cancelled)
{
    QList<Album> found;
    auto add = [&found](const QString &id, const QJsonObject &attributes = {}) {
        if (!id.isEmpty() && std::none_of(found.cbegin(), found.cend(), [&](const Album &a) { return a.id == id; }))
            found.append({id, attributes});
    };
    auto search = [&](const QString &term, const QString &type) {
        QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/search"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("term"), QString::fromUtf8(QUrl::toPercentEncoding(term)));
        q.addQueryItem(QStringLiteral("types"), type);
        q.addQueryItem(QStringLiteral("storefront"), QStringLiteral("us"));
        q.addQueryItem(QStringLiteral("limit"), QStringLiteral("25"));
        q.addQueryItem(QStringLiteral("extend"), QStringLiteral("editorialArtwork"));
        url.setQuery(q);
        const HttpJsonResult res = httpGetJson(url, cancelled);
        if (res.status != 200)
            *answered = false;
        return res.object.value(QStringLiteral("results")).toObject()
            .value(type).toObject().value(QStringLiteral("data")).toArray();
    };
    const QStringList artists = splitArtists(artist);
    const QString searchArtist = artists.isEmpty() ? artist : artists.first();

    if (album.isEmpty()) {
        if (step == 0)
            for (const QString &id : resolveAlbumCandidates(title, artist, album, durationSeconds, cancelled).albumIds)
                add(id);
    } else if (step == 0) {
        for (const QJsonValue &row : search(album + QLatin1Char(' ') + searchArtist, QStringLiteral("albums"))) {
            const QJsonObject item = row.toObject();
            const QJsonObject attributes = item.value(QStringLiteral("attributes")).toObject();
            if (sameAlbum(attributes, album, artist))
                add(item.value(QStringLiteral("id")).toString(), attributes);
        }
    } else if (step < 3) {
        // The search leaves some albums and explicit songs out, but another song leads there.
        for (const QJsonValue &row : search((step == 1 ? title : album) + QLatin1Char(' ') + searchArtist, QStringLiteral("songs"))) {
            const QJsonObject attributes = row.toObject().value(QStringLiteral("attributes")).toObject();
            if (matchTitle(attributes.value(QStringLiteral("albumName")).toString(), album) >= 5.0
                && matchArtist(attributes.value(QStringLiteral("artistName")).toString(), artist) > 0.0)
                add(albumIdFromUrl(attributes.value(QStringLiteral("url")).toString()));
        }
    } else {
        for (const QString &id : lookupSiblingAlbumsByArtist(artist, album, {}, cancelled))
            add(id);
    }
    return found;
}

QJsonObject albumAttributes(const QString &albumId, int *status, const Cancelled &cancelled)
{
    QUrl url(QString::fromLatin1(kLyricsFlowRoot) + QStringLiteral("/albums/") + albumId);
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("storefront"), QStringLiteral("us"));
    // Without the web platform the answer leaves the editorial artwork out.
    q.addQueryItem(QStringLiteral("platform"), QStringLiteral("web"));
    q.addQueryItem(QStringLiteral("extend"), QStringLiteral("editorialArtwork"));
    url.setQuery(q);
    const HttpJsonResult res = httpGetJson(url, cancelled);
    if (status)
        *status = res.status;
    return res.object.value(QStringLiteral("data")).toArray().first().toObject()
        .value(QStringLiteral("attributes")).toObject();
}

bool sameAlbum(const QJsonObject &attributes, const QString &album, const QString &artist)
{
    return (album.isEmpty() || matchTitle(attributes.value(QStringLiteral("name")).toString(), album) >= 5.0)
        && (artist.isEmpty() || matchArtist(attributes.value(QStringLiteral("artistName")).toString(), artist) > 0.0);
}

QByteArray download(const QUrl &url, int maxBytes, const Cancelled &cancelled)
{
    return httpGetRaw(url, QStringLiteral("image/*"), maxBytes, cancelled).body;
}

} // namespace Catalog
