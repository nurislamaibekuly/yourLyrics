#pragma once

#include <QColor>
#include <QElapsedTimer>
#include <QHash>
#include <QImage>
#include <QJsonObject>
#include <QList>
#include <QNetworkAccessManager>
#include <QObject>
#include <QSettings>
#include <QTcpSocket>
#include <QTimer>
#include <QUdpSocket>
#include <QVariantList>
#include <QVector3D>
#include <functional>

// Puts the cover's colours on the keyboard and other desk lights (through OpenRGB, on this
// computer) and on Philips Hue lamps (through the bridge, on the home network). Colours only
// ever fade, and everything gets its own light back when this is turned off.
class LightShow final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool deskSupported READ deskSupported CONSTANT)
    Q_PROPERTY(bool deskOn READ deskOn WRITE setDeskOn NOTIFY changed)
    Q_PROPERTY(QString deskStatus READ deskStatus NOTIFY changed)
    Q_PROPERTY(bool roomOn READ roomOn WRITE setRoomOn NOTIFY changed)
    Q_PROPERTY(bool roomPaired READ roomPaired NOTIFY changed)
    Q_PROPERTY(QString roomStatus READ roomStatus NOTIFY changed)
    // {label, value} of every room on the bridge, the whole home first.
    Q_PROPERTY(QVariantList rooms READ rooms NOTIFY changed)
    Q_PROPERTY(QString room READ room WRITE setRoom NOTIFY changed)

public:
    explicit LightShow(QObject *parent = nullptr);
    ~LightShow() override;

    // Three colours that stand for this picture, the strongest first.
    static QList<QColor> paletteOf(const QImage &image);

    void setCover(const QImage &image);
    void setPlaying(bool playing);
    // Gives every light back. Blocks for a moment, for use while quitting.
    void shutdown();

    static bool deskSupported();
    bool deskOn() const { return m_deskOn; }
    void setDeskOn(bool on);
    QString deskStatus() const { return m_deskStatus; }

    bool roomOn() const { return m_roomOn; }
    void setRoomOn(bool on);
    bool roomPaired() const { return !m_hueUser.isEmpty(); }
    QString roomStatus() const { return m_roomStatus; }
    QVariantList rooms() const { return m_rooms; }
    QString room() const { return m_room; }
    void setRoom(const QString &id);
    Q_INVOKABLE void forgetBridge();
    Q_INVOKABLE void reset();

    // Where to look, changed by tests.
    void setDeskAddress(const QString &host, quint16 port) { m_deskHost = host; m_deskPort = port; }
    void setBridgeForTest(const QString &address) { m_testBridge = address; }

signals:
    void changed();

private:
    struct Desk {
        quint32 index = 0;
        int leds = 0;
        QByteArray restoreMode;   // ready-made packet bodies that bring back what it showed
        QByteArray restoreColors;
    };
    struct Lamp {
        QJsonObject before;
    };

    void setDeskStatus(const QString &text);
    void setRoomStatus(const QString &text);

    void deskConnect();
    void deskSend(quint32 device, quint32 id, const QByteArray &body = {});
    void deskRead();
    void deskRestore();
    void deskFrame();
    static bool parseDesk(const QByteArray &data, Desk &desk);

    void findBridge();
    void tryBridge(const QString &address);
    void pair();
    void loadRooms();
    void lightRoom();
    void restoreRoom(const std::function<void()> &done = {});
    void sendLamps(QList<QPair<QString, QJsonObject>> queue, quint64 turn, const std::function<void()> &done);
    void hue(const QByteArray &verb, const QString &path, const QJsonObject &body,
             const std::function<void(const QJsonDocument &)> &done);

    QSettings m_settings;
    QNetworkAccessManager m_net;
    QList<QColor> m_palette;
    bool m_playing = false;

    bool m_deskOn = false;
    QString m_deskStatus;
    QString m_deskHost = QStringLiteral("127.0.0.1");
    quint16 m_deskPort = 6742;
    QTcpSocket m_desk;
    QByteArray m_deskBuffer;
    QList<Desk> m_desks;
    int m_deskWaiting = 0;
    QTimer m_deskRetry;
    QTimer m_deskTimer;
    QElapsedTimer m_deskClock;
    double m_phase = 0;
    double m_level = 0;
    QList<QVector3D> m_shown;

    bool m_roomOn = false;
    QString m_roomStatus;
    QString m_testBridge;
    QString m_hueAddress;
    QString m_hueUser;
    QVariantList m_rooms;
    QString m_room;
    QUdpSocket m_finder;
    bool m_finding = false;
    QTimer m_findTimeout;
    QTimer m_pairTimer;
    int m_pairTries = 0;
    QTimer m_roomTimer;
    quint64 m_roomTurn = 0;
    QHash<QString, Lamp> m_lamps;
};
