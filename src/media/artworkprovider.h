#pragma once

#include <QImage>
#include <QList>
#include <QMutex>
#include <QByteArray>
#include <QQuickImageProvider>

// Thread-safe in-memory image provider ("image://artwork/<rev>") that decodes
// base64 artwork payloads from macOS MediaRemote (JPEG, PNG, TIFF, HEIC, WebP)
// using ImageIO / CoreGraphics natively with zero temp files.
class ArtworkImageProvider : public QQuickImageProvider
{
public:
    ArtworkImageProvider();

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

    // Decodes raw image bytes (JPEG/PNG/TIFF/HEIC) and returns a new image:// URL,
    // or empty string if decoding fails.
    QString setArtworkBytes(const QByteArray &bytes);
    void clear();
    // Shows the person's own cover instead of the player's until called with an empty path.
    // Returns its image:// URL, or an empty string.
    QString setCustomArtwork(const QString &path);
    QImage currentImage() const;
    static QImage decode(const QByteArray &bytes);
    // Which side of a wide window this cover should touch: -1 left, 1 right, 0 neither.
    double lean(const QString &url) const;
    static double leanOf(const QImage &image);

private:
    mutable QMutex m_mutex;
    QImage m_current;
    QImage m_custom;
    struct Stored {
        quint64 revision;
        QByteArray hash;
        QImage image;
        double lean = 0;
    };
    // The same cover keeps its URL, so songs of one album don't reload it.
    const Stored *find(const QByteArray &hash) const;
    QString store(const QByteArray &hash, const QImage &image, double lean);
    QList<Stored> m_history;
    quint64 m_revision = 0;
};
