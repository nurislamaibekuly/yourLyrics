#pragma once

#include <QByteArray>
#include <QJsonObject>
#include <QList>
#include <QString>
#include <QUrl>

#include <atomic>
#include <memory>

// The Apple Music catalogue lookups shared by the animated and the wide artwork.
// They block, so call them from a worker thread. Implemented in animatedartprovider.cpp.
namespace Catalog {
using Cancelled = std::shared_ptr<std::atomic<bool>>;

struct Album {
    QString id;
    QJsonObject attributes; // empty unless the search returned them
};
// The album this song is on, in its editions. Each step looks somewhere else, for when the
// one before found nothing; `answered` turns false when a request failed.
constexpr int albumSteps = 4;
QList<Album> findAlbums(int step, const QString &title, const QString &artist, const QString &album,
                        double durationSeconds, bool *answered, const Cancelled &cancelled);
// The attributes of one album, with its editorial artwork. `status` is the HTTP status, 0 without one.
QJsonObject albumAttributes(const QString &albumId, int *status, const Cancelled &cancelled);
bool sameAlbum(const QJsonObject &attributes, const QString &album, const QString &artist);
QByteArray download(const QUrl &url, int maxBytes, const Cancelled &cancelled);
}
