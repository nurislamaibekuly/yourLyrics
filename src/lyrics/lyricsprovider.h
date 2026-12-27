#pragma once

#include <QHash>
#include <QMutex>
#include <QObject>
#include <QString>
#include <QThread>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

#include <atomic>
#include <memory>

// Runs the lyrics provider waterfall off the GUI thread using Qt6::Network
// with in-memory + persistent disk cache (30-day TTL, ±2s duration tolerance)
// and immediate cancellation on track switches:
//   1. LyricsFlow track lookup + LyricsFlow Community
//   2. Unison (Better Lyrics)
//   3. LyricsFlow Catalog (with explicit/word-level edition fallback)
//   4. Paxsenix (Apple Music TTML)
//   5. Better Lyrics TTML
//   6. lrc.red (search + TTML by ISRC)
//   7. Better Lyrics QQ (QRC)
//   8. LiriQo
//   9. AMLL TTML DB (catalog ID + raw-lyrics-index.jsonl fallback)
//  10. LRCLIB (exact get + search fallback)
class LyricsProvider final : public QObject
{
    Q_OBJECT

public:
    enum class Resolver { FlowCommunity, Unison, FlowCatalog, Paxsenix, BetterLyrics, LrcRed, BetterLyricsQq, Liriqo, Amll, LrcLib };

    struct Source {
        Resolver resolver;
        QString id;
        QString label;
    };

    static constexpr auto preferencesKey = "lyrics/providers";
    static const QList<Source> &sources();
    static QStringList normalizeSourcePreferences(const QStringList &saved);

    struct TrackQuery {
        QString title;
        QString artist;
        QString album;
        double durationSeconds = 0.0;
    };

    struct LyricsAsset {
        QString text;
        QString format;
        QString source;
        bool timed = true;
        bool wordLevel = false;
        QString rating;
        QString communityAuthor;
        QString communityAuthorUrl;
    };

    struct LyricsFlowCandidate {
        QString id;
        QString albumId;
        QString title;
        QString artist;
        QString album;
        QString rating;
        double duration = 0.0;
        bool synced = false;
        QString artworkUrl;
    };

    struct LyricsFlowResolved {
        LyricsFlowCandidate candidate;
        double score = 0.0;
        bool hasDurationDelta = false;
        double durationDelta = 0.0;
        QString storefront;
    };

    struct AmllIndexEntry {
        QString rawLyricFile;
        QStringList musicNames;
        QStringList artists;
        QStringList albums;
    };

    explicit LyricsProvider(QObject *parent = nullptr);
    ~LyricsProvider() override;

    // Starts (or returns cached) lyrics lookup for track. Returns a monotonic
    // request ID; cancels any previous in-flight lookup immediately.
    quint64 fetch(const TrackQuery &track);
    void cancel();

    // Per-song choice made in the Lyrics sheet: one source to use, and/or a
    // different title and artist to search with. Empty values mean automatic.
    static void setTrackOverride(const QString &title, const QString &artist,
                                 const QString &sourceId,
                                 const QString &searchTitle, const QString &searchArtist);
    static QVariantMap trackOverride(const QString &title, const QString &artist);
    static QVariantList sourceList();

    // Shared cache directory path (AppDataLocation/lyrics-cache).
    static QString cacheDirectory();

signals:
    void lyricsResolved(quint64 requestId,
                        const QVariantList &lines,
                        const QString &source,
                        const QString &communityAuthor,
                        const QString &communityAuthorUrl,
                        const QVariantMap &credits);

private:
    struct AbortChannel {
        QMutex mutex;
        QObject *target = nullptr;
        void set(QObject *obj);
        void abort();
    };

    struct ActiveJob {
        quint64 id = 0;
        std::shared_ptr<std::atomic<bool>> cancelled;
        std::shared_ptr<AbortChannel> abortChannel;
    };

    struct SharedCaches {
        QMutex mutex;
        QHash<QString, LyricsAsset> memoryCache;
        QHash<QString, std::pair<bool, LyricsFlowResolved>> flowTrackCache;
        bool amllIndexLoaded = false;
        QVector<AmllIndexEntry> amllIndex;
    };

    void cancelActiveJob(bool waitForAll);

    quint64 m_nextRequestId = 0;
    ActiveJob m_activeJob;
    QVector<QThread *> m_liveThreads;
    std::shared_ptr<SharedCaches> m_caches;
};
