#pragma once

#include <QImage>
#include <QList>
#include <QMutex>
#include <QPair>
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
    QImage currentImage() const;

private:
    static QImage decodeNativeImage(const QByteArray &bytes);

    mutable QMutex m_mutex;
    QImage m_current;
    QList<QPair<quint64, QImage>> m_history;
    quint64 m_revision = 0;
};
