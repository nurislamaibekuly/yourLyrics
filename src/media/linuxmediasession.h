#pragma once

#include <QDBusObjectPath>
#include <QJsonObject>
#include <QMap>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

class QNetworkReply;

// Reads and controls MPRIS players on the user's desktop D-Bus session.
class LinuxMediaSession final : public QObject
{
    Q_OBJECT

public:
    explicit LinuxMediaSession(QObject *parent = nullptr);

    void start();
    void stop();
    void refresh();
    void command(const QString &action);
    void seek(double seconds);
    // Prefers this player over the others while it is open; empty picks by itself.
    void follow(const QString &id);
    void setWatching(bool watching);

signals:
    void snapshotReceived(const QJsonObject &payload);
    void sourcesChanged(const QVariantList &sources);

private:
    void finishPoll();
    void reportSources();
    void lookUpName(const QString &service);
    void updateArtwork(const QUrl &url);
    void publish();

    QTimer m_pollTimer;
    bool m_polling = false;
    quint64 m_generation = 0;
    qsizetype m_pendingPlayers = 0;
    QMap<QString, QVariantMap> m_players;
    QString m_service;
    QString m_followed;
    bool m_watching = false;
    QMap<QString, QString> m_names;
    QVariantMap m_properties;
    QDBusObjectPath m_trackId;
    QJsonObject m_snapshot;
    int m_emptyPolls = 0;
    qint64 m_polledAtMs = 0;
    QNetworkAccessManager m_network;
    QPointer<QNetworkReply> m_artworkReply;
    QUrl m_artworkUrl;
    QString m_artworkBase64;
};
