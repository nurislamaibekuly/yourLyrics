#pragma once

#include <QImage>
#include <QObject>
#include <QString>
#include <QTimer>
#include <QVector>

#include <atomic>
#include <memory>

class QThread;

// A wide picture for the current album, for immersive artwork without lyrics: Apple Music's
// own banner photo, where the album has one. Everything else keeps its blurred cover.
class WideArtProvider final : public QObject
{
    Q_OBJECT
    // file:// URL, or empty while there is none.
    Q_PROPERTY(QString url READ url NOTIFY urlChanged)

public:
    explicit WideArtProvider(QObject *parent = nullptr);
    ~WideArtProvider() override;

    QString url() const { return m_url; }

    Q_INVOKABLE void request(const QString &title, const QString &artist, const QString &album,
                             double durationSeconds, bool enabled);

    // Some banners come with a "Spatial Audio" label drawn into them. Takes it out again;
    // returns false, leaving the image alone, when there is none.
    static bool removeSpatialLabel(QImage &image);

signals:
    void urlChanged();

private:
    void setUrl(const QString &url);
    void cancel();

    QString m_url;
    QString m_key;
    quint64 m_request = 0;
    // The last album's picture stays until the next one is known, but not forever.
    QTimer m_giveUp;
    std::shared_ptr<std::atomic<bool>> m_cancelled;
    QVector<QThread *> m_threads;
};
