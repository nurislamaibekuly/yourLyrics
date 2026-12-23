#pragma once

#include <QHash>
#include <QImage>
#include <QMutex>
#include <QObject>
#include <QSet>
#include <QString>
#include <QThread>
#include <QVector>

#include <atomic>
#include <memory>

// Native C++20 animated artwork resolver:
// Resolves Apple Music / LyricsFlow catalog album IDs and fetches high-quality
// animated artwork HLS video URLs for both "square" (macOS/iPadOS/tvOS/landscape)
// and "tall" (portrait iOS extended animated artwork) aspects.
class AnimatedArtProvider final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString videoUrl READ videoUrl NOTIFY artChanged)
    Q_PROPERTY(QString activeAspect READ activeAspect NOTIFY artChanged)
    Q_PROPERTY(bool active READ active NOTIFY artChanged)
    // The person's own file, which plays even when animated covers are turned off.
    Q_PROPERTY(bool custom READ custom NOTIFY customChanged)
    // Still image of the loop's first frame, for the backdrop. Empty until decoded.
    Q_PROPERTY(QString frameUrl READ frameUrl NOTIFY frameChanged)

public:
    explicit AnimatedArtProvider(QObject *parent = nullptr);
    ~AnimatedArtProvider() override;

    QString videoUrl() const { return m_videoUrl; }
    QString activeAspect() const { return m_activeAspect; }
    bool active() const { return !m_videoUrl.isEmpty(); }
    QString frameUrl() const { return m_frameUrl; }
    bool custom() const { return m_custom; }

    Q_INVOKABLE void request(const QString &title,
                             const QString &artist,
                             const QString &album,
                             double durationSeconds,
                             const QString &aspect,
                             bool enabled);
    Q_INVOKABLE void clear();

signals:
    void artChanged();
    void customChanged();
    void frameChanged();

private:
    struct CacheEntry {
        QString url;
        qint64 expiresAtMs = 0;
    };

    struct SharedCache {
        QMutex mutex;
        QHash<QString, CacheEntry> trackCache;
        QHash<QString, CacheEntry> urlCache;
        QSet<QString> negativeCache;
    };

    void cancelActive(bool waitForAll);
    void applyResult(quint64 reqId, const QString &url, const QString &aspect);
    void updateFrame();
    void saveFrame(const QImage &image, const QString &path);
    void setFrameUrl(const QString &url);
    void setCustom(bool custom);

    quint64 m_nextRequestId = 0;
    std::shared_ptr<std::atomic<bool>> m_activeCancelled;
    QVector<QThread *> m_liveThreads;
    std::shared_ptr<SharedCache> m_cache;

    QString m_lastRequestKey;
    QString m_videoUrl;
    QString m_activeAspect;
    bool m_custom = false;

    QString m_frameSource; // video URL that m_frameUrl belongs to
    QString m_frameUrl;
    QObject *m_frameGrabber = nullptr;
};
