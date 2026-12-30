#pragma once

#include <QImage>
#include <QObject>
#include <QString>
#include <QVariantList>

class ArtworkImageProvider;
class QQuickItem;

// Renders 1024px Apple Music-style Share Lyrics PNG cards using a live GPU grab
// of the active AMLBG Backdrop, radial+vertical vignette, additive (`lighter`)
// 800-weight lyrics with RTL/duet alignment & SF Arabic, 2-layer Gaussian artwork
// drop shadows, and glyph-masked frosted backdrop text for title & artist.
class ShareLyricsExporter final : public QObject
{
    Q_OBJECT

public:
    explicit ShareLyricsExporter(ArtworkImageProvider *artworkProvider,
                                 QObject *parent = nullptr);

    Q_INVOKABLE void copyImage(QQuickItem *backdropItem,
                               const QVariantList &lines,
                               const QString &title,
                               const QString &artist,
                               const QString &fontFamily,
                               const QString &arabicFontFamily);

    Q_INVOKABLE void saveImage(QQuickItem *backdropItem,
                               const QVariantList &lines,
                               const QString &title,
                               const QString &artist,
                               const QString &fontFamily,
                               const QString &arabicFontFamily);

    // The same for a card that is drawn already.
    Q_INVOKABLE void copyCard(const QImage &card, const QString &defaultName);
    Q_INVOKABLE void saveCard(const QImage &card, const QString &defaultName);

signals:
    void copyFinished(bool ok);
    void saveFinished(bool ok, bool cancelled, const QString &message);

private:
    template <typename Callback>
    void grabBackdropAndRun(QQuickItem *backdropItem, Callback &&cb);

    QImage renderCard(const QImage &backdropSnapshot,
                      const QVariantList &lines,
                      const QString &title,
                      const QString &artist,
                      const QString &fontFamily,
                      const QString &arabicFontFamily) const;

    static QString sanitizeFilename(const QString &title, const QString &artist);

    ArtworkImageProvider *m_artworkProvider = nullptr;
};
