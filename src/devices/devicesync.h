#pragma once

#include <QHash>
#include <QImage>
#include <QJsonArray>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSettings>
#include <QThreadPool>
#include <QTimer>
#include <QVariantMap>
#include <functional>

class QNetworkReply;

// Shows the song one device plays on every device with the same code, at the same moment.
// The device that plays shares; a device with nothing playing follows it, and its buttons
// work the player on the other one. Everything is encrypted with a key made from the code, so
// the server in between only passes it on.
class DeviceSync final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString code READ code NOTIFY changed)
    // Web page that shows the song, and opens the app where it is installed. The code is behind
    // the #, which browsers keep to themselves.
    Q_PROPERTY(QString link READ link NOTIFY changed)
    Q_PROPERTY(QString server READ server WRITE setServer NOTIFY changed)
    Q_PROPERTY(QString deviceName READ deviceName WRITE setDeviceName NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    // Names of the other devices that are there now.
    Q_PROPERTY(QStringList others READ others NOTIFY changed)
    // Name of the device whose song is shown here, or empty.
    Q_PROPERTY(QString following READ following NOTIFY changed)

public:
    struct Song {
        QString title, artist, album;
        double duration = 0;
        double position = 0;
        bool playing = false;
        bool valid = false;
        bool operator==(const Song &) const = default;
    };
    // The player on this device. Set once by attach().
    struct Player {
        std::function<Song()> song;               // what plays here itself, never what is followed
        std::function<QImage()> cover;
        std::function<bool()> isFollowing;
        std::function<void(const QVariantMap &)> follow;
        std::function<void()> unfollow;
        std::function<void(const QString &, double)> command;
    };

    explicit DeviceSync(QObject *parent = nullptr);
    ~DeviceSync() override;

    template <typename Backend> void attach(Backend *backend, std::function<QImage()> cover)
    {
        m_player.song = [backend]() -> Song {
            if (backend->isFollowing() || backend->duration() <= 0)
                return {};
            return {backend->title(), backend->artist(), backend->album(), backend->duration(),
                    backend->livePosition(), backend->playing(), true};
        };
        m_player.cover = std::move(cover);
        m_player.isFollowing = [backend]() { return backend->isFollowing(); };
        m_player.follow = [backend](const QVariantMap &song) { backend->follow(song); };
        m_player.unfollow = [backend]() { backend->unfollow(); };
        m_player.command = [backend](const QString &name, double value) {
            if (name == QLatin1String("play")) backend->play();
            else if (name == QLatin1String("pause")) backend->pause();
            else if (name == QLatin1String("next")) backend->next();
            else if (name == QLatin1String("previous")) backend->previous();
            else if (name == QLatin1String("seek")) backend->seek(value);
        };
        connect(backend, &Backend::trackChanged, this, &DeviceSync::localChanged);
        connect(backend, &Backend::playingChanged, this, &DeviceSync::localChanged);
        connect(backend, &Backend::controlsChanged, this, &DeviceSync::localChanged);
        connect(backend, &Backend::positionChanged, this, &DeviceSync::localMoved);
        connect(backend, &Backend::remoteCommand, this, &DeviceSync::sendCommand);
        begin();
    }
    void setPlayerForTest(const Player &player) { m_player = player; begin(); }

    QString code() const;
    QString link() const { return m_code.isEmpty() || m_server.isEmpty() ? QString() : m_server + QLatin1String("/#") + m_code; }
    QString server() const { return m_server; }
    void setServer(const QString &address);
    QString deviceName() const { return m_name; }
    void setDeviceName(const QString &name);
    QString status() const { return m_status; }
    QStringList others() const;
    QString following() const;

    Q_INVOKABLE void createCode();
    // False when this can't be a code.
    Q_INVOKABLE bool join(const QString &code);
    Q_INVOKABLE void leave();
    Q_INVOKABLE void joinAt(const QString &code, const QString &server);
    Q_INVOKABLE void copyCode() const;
    // Android stops background work: closes the connection there and opens it again.
    void setBackgrounded(bool backgrounded);
    // Tells the others goodbye. Blocks for a moment, for use while quitting.
    void shutdown();

    static QString cleanCode(const QString &code);
    QByteArray seal(const QString &slot, const QByteArray &plain) const;
    QByteArray unseal(const QString &slot, const QByteArray &sealed) const; // empty when it isn't ours

public slots:
    // yourlyrics://join/<code>?server=<address>, from the web page. Only asks: see linkOpened.
    void openLink(const QUrl &url);
    void localChanged();
    void localMoved();
    void sendCommand(const QString &name, double value);

signals:
    void changed();
    // server is empty for the one in use.
    void linkOpened(const QString &code, const QString &server);

private:
    struct Peer {
        QString name;
        QJsonObject state;
        qint64 heard = 0; // this device's clock
        QByteArray cover;
        QString coverId;
    };
    struct Reply { int status = 0; QByteArray body; };

    void begin();
    void useCode(const QString &code);
    void connectRoom();
    void disconnectRoom();
    void setStatus(const QString &text);
    void poll();
    void askTime(int times);
    void post(const QString &slot, const QByteArray &plain, int tries = 2);
    void take(const QJsonObject &answer);
    void share(bool force = false);
    void shareCover();
    void choose();
    void show(const QString &id);
    void learnClock(const QJsonObject &answer, qint64 sent, qint64 received);
    double serverNow() const;
    QNetworkReply *request(const QByteArray &verb, const QString &path, const QByteArray &body, int timeoutMs,
                           const std::function<void(const Reply &)> &done);

    QSettings m_settings;
    QNetworkAccessManager m_net;
    QThreadPool m_pool; // Android
    Player m_player;
    QString m_id;
    QString m_name;
    QString m_server;
    QString m_code;
    QString m_roomName;
    QByteArray m_cipherKey;
    QByteArray m_macKey;
    QString m_status;

    bool m_active = false;
    bool m_backgrounded = false;
    quint64 m_session = 0;
    qint64 m_after = 0;
    int m_failures = 0;
    QHash<QString, Peer> m_peers;
    QString m_leader;
    QJsonObject m_shownState;
    QString m_shownCover;

    QTimer m_shareTimer;
    QTimer m_beat;
    QTimer m_retry;
    QPointer<QNetworkReply> m_goodbye;
    Song m_shared;
    double m_sharedAt = 0;
    qint64 m_since = 0;    // when this device last started playing, and stopped (server time)
    qint64 m_stopped = 0;
    QString m_coverSong;
    qint64 m_coverKey = 0;
    QString m_coverId;
    QJsonArray m_commands;
    QList<QString> m_doneCommands;

    struct Sample { double offset; qint64 trip; };
    QList<Sample> m_samples;
    double m_offset = 0;
    bool m_clockReady = false;
    QHash<QString, QByteArray> m_posting; // slots with a message on its way, and what waits
};
