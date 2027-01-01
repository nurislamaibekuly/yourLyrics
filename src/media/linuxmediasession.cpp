#include "linuxmediasession.h"

#include <QDateTime>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingReply>
#include <QDebug>
#include <QFile>
#include <QFileInfo>
#include <QNetworkReply>
#include <QNetworkRequest>

#include <algorithm>
#include <utility>
#include <cmath>

namespace {
const auto kPlayerPrefix = QStringLiteral("org.mpris.MediaPlayer2.");
const auto kPlayerPath = QStringLiteral("/org/mpris/MediaPlayer2");
const auto kPlayerInterface = QStringLiteral("org.mpris.MediaPlayer2.Player");
constexpr qsizetype kMaxArtworkBytes = 8 * 1024 * 1024;
constexpr int kBusTimeoutMs = 1200;

QDBusMessage playerCall(const QString &service, const QString &method)
{
    return QDBusMessage::createMethodCall(service, kPlayerPath, kPlayerInterface, method);
}

QVariantMap metadata(const QVariantMap &properties)
{
    return qdbus_cast<QVariantMap>(properties.value(QStringLiteral("Metadata")));
}

bool flag(const QVariantMap &properties, const QString &name)
{
    return properties.value(name).toBool();
}

int playerPriority(const QVariantMap &properties)
{
    if (metadata(properties).value(QStringLiteral("xesam:title")).toString().trimmed().isEmpty())
        return 0;
    const auto status = properties.value(QStringLiteral("PlaybackStatus")).toString();
    if (status == QLatin1String("Playing"))
        return 2;
    return status == QLatin1String("Paused") ? 1 : 0;
}

// "org.mpris.MediaPlayer2.firefox.instance_1_42" is the app "firefox", whatever its instance.
QString appId(const QString &service)
{
    return service.mid(kPlayerPrefix.size()).section(QStringLiteral(".instance"), 0, 0);
}
}

LinuxMediaSession::LinuxMediaSession(QObject *parent)
    : QObject(parent)
{
    m_pollTimer.setInterval(700);
    connect(&m_pollTimer, &QTimer::timeout, this, &LinuxMediaSession::refresh);
}

void LinuxMediaSession::start()
{
    if (!QDBusConnection::sessionBus().isConnected())
        qWarning() << "[linux-media] The D-Bus session bus is unavailable";
    m_pollTimer.start();
    refresh();
}

void LinuxMediaSession::stop()
{
    m_pollTimer.stop();
    ++m_generation;
    m_polling = false;
    m_pendingPlayers = 0;
    m_players.clear();
    m_service.clear();
    m_properties.clear();
    m_trackId = {};
    m_snapshot = {};
    m_emptyPolls = 0;
    updateArtwork({});
}

void LinuxMediaSession::refresh()
{
    if (!m_pollTimer.isActive() || m_polling)
        return;
    const auto bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        if (!m_service.isEmpty()) {
            m_players.clear();
            finishPoll();
        }
        return;
    }
    m_polling = true;
    const auto generation = m_generation;
    auto *names = new QDBusPendingCallWatcher(bus.asyncCall(QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
        QStringLiteral("org.freedesktop.DBus"), QStringLiteral("ListNames")), kBusTimeoutMs), this);
    connect(names, &QDBusPendingCallWatcher::finished, this, [this, bus, generation](QDBusPendingCallWatcher *watcher) {
        const QDBusPendingReply<QStringList> reply = *watcher;
        watcher->deleteLater();
        if (generation != m_generation)
            return;

        m_players.clear();
        if (reply.isValid()) {
            for (const QString &service : reply.value()) {
                if (!service.startsWith(kPlayerPrefix))
                    continue;
                auto message = QDBusMessage::createMethodCall(service, kPlayerPath,
                    QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("GetAll"));
                message << kPlayerInterface;
                ++m_pendingPlayers;
                auto *player = new QDBusPendingCallWatcher(bus.asyncCall(message, kBusTimeoutMs), this);
                connect(player, &QDBusPendingCallWatcher::finished, this,
                        [this, generation, service](QDBusPendingCallWatcher *pending) {
                    const QDBusPendingReply<QVariantMap> properties = *pending;
                    pending->deleteLater();
                    if (generation != m_generation)
                        return;
                    if (properties.isValid())
                        m_players.insert(service, properties.value());
                    m_polledAtMs = QDateTime::currentMSecsSinceEpoch();
                    if (--m_pendingPlayers == 0)
                        finishPoll();
                });
            }
        }
        if (m_pendingPlayers == 0)
            finishPoll();
    });
}

void LinuxMediaSession::finishPoll()
{
    m_polling = false;
    QString selected = m_service;
    int priority = playerPriority(m_players.value(selected));
    // Keep the current player while it ties, including when another player pauses.
    for (auto it = m_players.cbegin(); it != m_players.cend(); ++it) {
        const int candidatePriority = playerPriority(it.value());
        if (candidatePriority > priority) {
            selected = it.key();
            priority = candidatePriority;
        }
    }
    // The player picked by the person wins as long as it has a song, even while paused.
    if (!m_followed.isEmpty()) {
        int best = 0;
        for (auto it = m_players.cbegin(); it != m_players.cend(); ++it) {
            const int candidatePriority = appId(it.key()) == m_followed ? playerPriority(it.value()) : 0;
            if (candidatePriority > best) {
                selected = it.key();
                priority = best = candidatePriority;
            }
        }
    }
    if (m_watching)
        reportSources();

    // A player can miss a poll (slow D-Bus reply, track change). Keep the
    // last state through a couple of empty polls (~2 s) before clearing.
    const bool empty = priority <= 0
        || metadata(m_players.value(selected)).value(QStringLiteral("xesam:title")).toString().trimmed().isEmpty();
    if (empty && !m_snapshot.value(QStringLiteral("title")).toString().isEmpty() && ++m_emptyPolls < 3)
        return;
    if (!empty)
        m_emptyPolls = 0;

    m_service = priority > 0 ? selected : QString();
    m_properties = m_players.value(m_service);
    const auto track = metadata(m_properties);
    m_trackId = qdbus_cast<QDBusObjectPath>(track.value(QStringLiteral("mpris:trackid")));
    m_snapshot = {{QStringLiteral("title"), track.value(QStringLiteral("xesam:title")).toString().trimmed()},
                  {QStringLiteral("artist"), qdbus_cast<QStringList>(track.value(QStringLiteral("xesam:artist"))).join(QStringLiteral(", "))},
                  {QStringLiteral("album"), track.value(QStringLiteral("xesam:album")).toString()},
                  {QStringLiteral("songLink"), m_trackId.path().startsWith(QLatin1String("/com/spotify/track/"))
                      ? m_trackId.path() : track.value(QStringLiteral("xesam:url")).toString()},
                  {QStringLiteral("bundleIdentifier"), m_service.mid(kPlayerPrefix.size())},
                  {QStringLiteral("elapsedTime"), m_properties.value(QStringLiteral("Position")).toDouble() / 1e6},
                  {QStringLiteral("timestampEpochMicros"), double(m_polledAtMs) * 1000.0},
                  {QStringLiteral("duration"), track.value(QStringLiteral("mpris:length")).toDouble() / 1e6},
                  {QStringLiteral("playing"), priority == 2},
                  {QStringLiteral("playbackRate"), m_properties.value(QStringLiteral("Rate"), 1.0).toDouble()},
                  {QStringLiteral("canControl"), flag(m_properties, QStringLiteral("CanControl"))}};
    updateArtwork(QUrl(track.value(QStringLiteral("mpris:artUrl")).toString()));
    publish();
}

void LinuxMediaSession::follow(const QString &id)
{
    m_followed = id;
    refresh();
}

void LinuxMediaSession::setWatching(bool watching)
{
    m_watching = watching;
    if (watching && !m_players.isEmpty())
        reportSources();
}

void LinuxMediaSession::reportSources()
{
    QMap<QString, QVariantMap> found;
    for (auto it = m_players.cbegin(); it != m_players.cend(); ++it) {
        const int priority = playerPriority(it.value());
        const QString id = appId(it.key());
        const bool playing = priority == 2;
        if (priority == 0 || (found.contains(id) && !playing))
            continue;
        if (!m_names.contains(id))
            lookUpName(it.key());
        const auto track = metadata(it.value());
        QString name = m_names.value(id);
        if (name.isEmpty())
            name = id.left(1).toUpper() + id.mid(1);
        found.insert(id, {{QStringLiteral("id"), id},
                          {QStringLiteral("name"), name},
                          {QStringLiteral("title"), track.value(QStringLiteral("xesam:title")).toString().trimmed()},
                          {QStringLiteral("artist"), qdbus_cast<QStringList>(track.value(QStringLiteral("xesam:artist"))).join(QStringLiteral(", "))},
                          {QStringLiteral("playing"), playing}});
    }
    QVariantList sources;
    for (const QVariantMap &source : std::as_const(found))
        sources.append(source);
    emit sourcesChanged(sources);
}

// The name the player shows people. Asked once per app.
void LinuxMediaSession::lookUpName(const QString &service)
{
    const QString id = appId(service);
    m_names.insert(id, QString());
    auto message = QDBusMessage::createMethodCall(service, kPlayerPath,
        QStringLiteral("org.freedesktop.DBus.Properties"), QStringLiteral("Get"));
    message << QStringLiteral("org.mpris.MediaPlayer2") << QStringLiteral("Identity");
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message, kBusTimeoutMs), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, id](QDBusPendingCallWatcher *pending) {
        const QDBusPendingReply<QDBusVariant> reply = *pending;
        pending->deleteLater();
        const QString name = reply.isValid() ? reply.value().variant().toString().trimmed() : QString();
        if (!name.isEmpty())
            m_names.insert(id, name);
    });
}

void LinuxMediaSession::command(const QString &action)
{
    if (m_service.isEmpty() || !flag(m_properties, QStringLiteral("CanControl")))
        return;
    const QString method = action.left(1).toUpper() + action.mid(1);
    const QString capability = (action == QLatin1String("next") || action == QLatin1String("previous"))
        ? QStringLiteral("CanGo") + method : QStringLiteral("Can") + method;
    if (flag(m_properties, capability))
        QDBusConnection::sessionBus().asyncCall(playerCall(m_service, method), kBusTimeoutMs);
}

void LinuxMediaSession::seek(double seconds)
{
    if (m_service.isEmpty() || m_trackId.path().isEmpty() || !flag(m_properties, QStringLiteral("CanSeek"))
        || !flag(m_properties, QStringLiteral("CanControl")) || !std::isfinite(seconds))
        return;
    auto message = playerCall(m_service, QStringLiteral("SetPosition"));
    message << QVariant::fromValue(m_trackId) << QVariant::fromValue(qRound64(std::clamp(seconds, 0.0, 1e10) * 1e6));
    QDBusConnection::sessionBus().asyncCall(message, kBusTimeoutMs);
}

void LinuxMediaSession::updateArtwork(const QUrl &url)
{
    if (url == m_artworkUrl)
        return;
    m_artworkUrl = url;
    if (m_artworkReply) {
        auto *previous = m_artworkReply.data();
        m_artworkReply.clear();
        previous->abort();
    }
    m_artworkBase64.clear();
    if (url.isLocalFile() && QFileInfo(url.toLocalFile()).isFile()) {
        QFile file(url.toLocalFile());
        if (file.open(QIODevice::ReadOnly) && file.size() <= kMaxArtworkBytes) {
            const QByteArray bytes = file.read(kMaxArtworkBytes + 1);
            if (bytes.size() <= kMaxArtworkBytes)
                m_artworkBase64 = QString::fromLatin1(bytes.toBase64());
        }
    } else if (url.scheme() == QLatin1String("http") || url.scheme() == QLatin1String("https")
               || (url.scheme() == QLatin1String("data") && url.toEncoded().size() <= kMaxArtworkBytes)) {
        QNetworkRequest request(url);
        request.setTransferTimeout(5000);
        auto *reply = m_network.get(request);
        m_artworkReply = reply;
        connect(reply, &QIODevice::readyRead, this, [reply]() {
            if (reply->bytesAvailable() > kMaxArtworkBytes)
                reply->abort();
        });
        connect(reply, &QNetworkReply::finished, this, [this, reply]() {
            reply->deleteLater();
            if (m_artworkReply != reply)
                return;
            m_artworkReply.clear();
            if (reply->error() == QNetworkReply::NoError && reply->bytesAvailable() <= kMaxArtworkBytes) {
                m_artworkBase64 = QString::fromLatin1(reply->readAll().toBase64());
                publish();
            }
        });
    }
}

void LinuxMediaSession::publish()
{
    auto payload = m_snapshot;
    if (!m_artworkBase64.isEmpty())
        payload.insert(QStringLiteral("artworkData"), m_artworkBase64);
    emit snapshotReceived(payload);
}
