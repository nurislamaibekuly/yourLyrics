#include "lightshow.h"

#include <QEventLoop>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QtEndian>

#include <algorithm>
#include <array>
#include <cmath>

namespace {
constexpr quint32 kCount = 0, kData = 1, kClientName = 50, kListUpdated = 100,
                  kUpdateLeds = 1050, kCustomMode = 1100, kUpdateMode = 1101;
constexpr int kFrameMs = 66;

template <typename T> void put(QByteArray &out, T value)
{
    const T little = qToLittleEndian(value);
    out.append(reinterpret_cast<const char *>(&little), sizeof(T));
}

// Reads little-endian values and never past the end.
struct Reader {
    const QByteArray &data;
    qsizetype at = 0;
    bool ok = true;
    template <typename T> T get()
    {
        if (at + qsizetype(sizeof(T)) > data.size()) { ok = false; return T{}; }
        const T value = qFromLittleEndian<T>(data.constData() + at);
        at += sizeof(T);
        return value;
    }
    void skip(qsizetype n) { if (n < 0 || at + n > data.size()) ok = false; else at += n; }
    void text() { skip(get<quint16>()); }
};

quint32 packed(const QVector3D &c)
{
    const auto part = [](float v) { return quint32(std::clamp(int(std::lround(v * 255)), 0, 255)); };
    return part(c.x()) | part(c.y()) << 8 | part(c.z()) << 16;
}

// The lamp colour space Hue uses.
QJsonArray toXy(const QColor &color)
{
    const auto linear = [](double v) { return v > 0.04045 ? std::pow((v + 0.055) / 1.055, 2.4) : v / 12.92; };
    const double r = linear(color.redF()), g = linear(color.greenF()), b = linear(color.blueF());
    const double x = r * 0.4124 + g * 0.3576 + b * 0.1805;
    const double y = r * 0.2126 + g * 0.7152 + b * 0.0722;
    const double z = r * 0.0193 + g * 0.1192 + b * 0.9505;
    const double sum = x + y + z;
    if (sum <= 0)
        return {0.3127, 0.3290};
    return {std::round(x / sum * 10000) / 10000, std::round(y / sum * 10000) / 10000};
}
}

LightShow::LightShow(QObject *parent)
    : QObject(parent)
    , m_deskOn(deskSupported() && m_settings.value(QStringLiteral("lights/desk"), false).toBool())
    , m_roomOn(m_settings.value(QStringLiteral("lights/room"), false).toBool())
    , m_hueAddress(m_settings.value(QStringLiteral("lights/hueAddress")).toString())
    , m_hueUser(m_settings.value(QStringLiteral("lights/hueUser")).toString())
    , m_room(m_settings.value(QStringLiteral("lights/hueRoom"), QStringLiteral("0")).toString())
{
    m_net.setTransferTimeout(5000);
    m_deskRetry.setSingleShot(true);
    m_deskRetry.setInterval(10000);
    connect(&m_deskRetry, &QTimer::timeout, this, &LightShow::deskConnect);
    m_deskTimer.setInterval(kFrameMs);
    connect(&m_deskTimer, &QTimer::timeout, this, &LightShow::deskFrame);
    connect(&m_desk, &QTcpSocket::connected, this, [this]() {
        m_deskBuffer.clear();
        m_desks.clear();
        deskSend(0, kClientName, QByteArray("yourLyrics", 11));
        deskSend(0, kCount);
    });
    connect(&m_desk, &QTcpSocket::readyRead, this, &LightShow::deskRead);
    connect(&m_desk, &QTcpSocket::errorOccurred, this, [this]() {
        m_deskTimer.stop();
        m_desks.clear();
        m_desk.abort();
        if (m_deskOn) {
            setDeskStatus(QStringLiteral("Open OpenRGB and start its server"));
            m_deskRetry.start();
        }
    });

    m_findTimeout.setSingleShot(true);
    connect(&m_findTimeout, &QTimer::timeout, this, [this]() {
        if (!m_finding)
            return;
        m_finding = false;
        m_finder.close();
        setRoomStatus(QStringLiteral("No Hue bridge found"));
    });
    connect(&m_finder, &QUdpSocket::readyRead, this, [this]() {
        while (m_finder.hasPendingDatagrams()) {
            QByteArray data(int(m_finder.pendingDatagramSize()), Qt::Uninitialized);
            QHostAddress from;
            m_finder.readDatagram(data.data(), data.size(), &from);
            if (m_finding && data.contains("_hue"))
                tryBridge(QHostAddress(from.toIPv4Address()).toString());
        }
    });
    m_pairTimer.setInterval(1500);
    connect(&m_pairTimer, &QTimer::timeout, this, &LightShow::pair);
    // Skipping through songs settles before the lamps follow.
    m_roomTimer.setSingleShot(true);
    m_roomTimer.setInterval(700);
    connect(&m_roomTimer, &QTimer::timeout, this, &LightShow::lightRoom);

    QTimer::singleShot(0, this, [this]() {
        if (m_deskOn)
            deskConnect();
        if (m_roomOn && roomPaired())
            loadRooms();
        else if (m_roomOn)
            findBridge();
    });
}

LightShow::~LightShow() = default;

bool LightShow::deskSupported()
{
#ifdef Q_OS_ANDROID
    return false;
#else
    return true;
#endif
}

QList<QColor> LightShow::paletteOf(const QImage &image)
{
    if (image.isNull())
        return {};
    const QImage small = image.scaled(32, 32, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                             .convertToFormat(QImage::Format_RGB32);
    struct Bin { double weight = 0, r = 0, g = 0, b = 0; };
    std::array<Bin, 18> bins{};
    double colourful = 0;
    for (int y = 0; y < small.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            const QColor c(line[x]);
            const double w = c.hsvSaturationF() * c.hsvSaturationF() * c.valueF();
            if (w < 0.03 || c.hsvHueF() < 0)
                continue;
            Bin &bin = bins[size_t(c.hsvHueF() * 18) % 18];
            bin.weight += w;
            bin.r += c.redF() * w;
            bin.g += c.greenF() * w;
            bin.b += c.blueF() * w;
            colourful += w;
        }
    }
    // Black and white covers get a soft white.
    if (colourful < 12)
        return {QColor(255, 214, 170), QColor(255, 228, 206), QColor(214, 226, 255)};

    QList<QColor> palette;
    std::array<bool, 18> used{};
    while (palette.size() < 3) {
        int best = -1;
        for (int i = 0; i < 18; ++i)
            if (!used[i] && (best < 0 || bins[i].weight > bins[best].weight))
                best = i;
        if (best < 0 || bins[best].weight < colourful * 0.04)
            break;
        for (int d = -1; d <= 1; ++d)
            used[(best + d + 18) % 18] = true;
        const Bin &bin = bins[best];
        const QColor mean = QColor::fromRgbF(float(bin.r / bin.weight), float(bin.g / bin.weight), float(bin.b / bin.weight));
        // Lamps wash colours out, so they start stronger than on the cover.
        palette << QColor::fromHsvF(mean.hsvHueF(), std::min(1.0f, mean.hsvSaturationF() * 1.25f + 0.1f), 1.0f);
    }
    for (int i = 0; palette.size() < 3; ++i)
        palette << palette[i];
    return palette;
}

void LightShow::setCover(const QImage &image)
{
    const QList<QColor> next = paletteOf(image);
    // Between songs there is no cover for a moment: keep the last colours.
    if (next.isEmpty() || next == m_palette)
        return;
    m_palette = next;
    if (m_deskOn && !m_desks.isEmpty() && !m_deskTimer.isActive())
        m_deskTimer.start();
    if (m_roomOn && m_playing)
        m_roomTimer.start();
}

void LightShow::setPlaying(bool playing)
{
    if (m_playing == playing)
        return;
    m_playing = playing;
    if (m_deskOn && !m_desks.isEmpty() && !m_deskTimer.isActive())
        m_deskTimer.start();
    if (m_roomOn && playing)
        m_roomTimer.start();
}

void LightShow::setDeskStatus(const QString &text)
{
    if (m_deskStatus == text)
        return;
    m_deskStatus = text;
    emit changed();
}

void LightShow::setRoomStatus(const QString &text)
{
    if (m_roomStatus == text)
        return;
    m_roomStatus = text;
    emit changed();
}

// --- Keyboard and desk, through OpenRGB ---

void LightShow::setDeskOn(bool on)
{
    if (!deskSupported() || m_deskOn == on)
        return;
    m_deskOn = on;
    m_settings.setValue(QStringLiteral("lights/desk"), on);
    if (on) {
        deskConnect();
    } else {
        m_deskRetry.stop();
        deskRestore();
        m_desk.disconnectFromHost();
        m_deskStatus.clear();
    }
    emit changed();
}

void LightShow::deskConnect()
{
    if (!m_deskOn || m_desk.state() != QAbstractSocket::UnconnectedState)
        return;
    if (m_deskStatus.isEmpty())
        setDeskStatus(QStringLiteral("Looking for OpenRGB"));
    m_desk.connectToHost(m_deskHost, m_deskPort);
}

void LightShow::deskSend(quint32 device, quint32 id, const QByteArray &body)
{
    QByteArray packet("ORGB", 4);
    put<quint32>(packet, device);
    put<quint32>(packet, id);
    put<quint32>(packet, quint32(body.size()));
    m_desk.write(packet + body);
}

void LightShow::deskRead()
{
    m_deskBuffer += m_desk.readAll();
    while (m_deskBuffer.size() >= 16) {
        const quint32 device = qFromLittleEndian<quint32>(m_deskBuffer.constData() + 4);
        const quint32 id = qFromLittleEndian<quint32>(m_deskBuffer.constData() + 8);
        const quint32 size = qFromLittleEndian<quint32>(m_deskBuffer.constData() + 12);
        if (!m_deskBuffer.startsWith("ORGB") || size > 8 * 1024 * 1024) {
            m_desk.abort();
            m_deskRetry.start();
            return;
        }
        if (m_deskBuffer.size() < qsizetype(16 + size))
            return;
        const QByteArray body = m_deskBuffer.mid(16, size);
        m_deskBuffer.remove(0, 16 + size);

        if (id == kListUpdated) {
            m_deskTimer.stop();
            m_desks.clear();
            deskSend(0, kCount);
        } else if (id == kCount && body.size() >= 4) {
            const quint32 count = std::min<quint32>(qFromLittleEndian<quint32>(body.constData()), 64);
            m_deskWaiting = int(count);
            for (quint32 i = 0; i < count; ++i)
                deskSend(i, kData);
            if (count == 0)
                setDeskStatus(QStringLiteral("OpenRGB has no devices"));
        } else if (id == kData) {
            Desk desk;
            desk.index = device;
            if (parseDesk(body, desk) && desk.leds > 0)
                m_desks << desk;
            if (--m_deskWaiting == 0) {
                for (const Desk &d : std::as_const(m_desks))
                    deskSend(d.index, kCustomMode);
                const auto n = m_desks.size();
                setDeskStatus(n == 0 ? QStringLiteral("No keyboard or mouse found")
                              : n == 1 ? QStringLiteral("1 device") : QStringLiteral("%1 devices").arg(n));
                if (n > 0 && !m_palette.isEmpty())
                    m_deskTimer.start();
            }
        }
    }
}

// The first, oldest form of OpenRGB's description, which every version still answers with.
bool LightShow::parseDesk(const QByteArray &data, Desk &desk)
{
    Reader in{data};
    in.get<quint32>();
    const int type = in.get<qint32>();
    // Strip, keyboard, mouse, mat, headset and its stand. Parts inside the computer are left alone.
    if (type < 4 || type > 9)
        return false;
    for (int i = 0; i < 5; ++i) // name, description, version, serial, location
        in.text();
    const int modes = in.get<quint16>();
    const int active = in.get<qint32>();
    for (int i = 0; i < modes && in.ok; ++i) {
        const qsizetype from = in.at;
        in.text();
        in.skip(4 * 9); // value, flags, speeds, colour counts, speed, direction, colour mode
        in.skip(4 * qsizetype(in.get<quint16>()));
        if (i == active && in.ok) {
            const QByteArray mode = data.mid(from, in.at - from);
            put<quint32>(desk.restoreMode, quint32(mode.size() + 8));
            put<qint32>(desk.restoreMode, active);
            desk.restoreMode += mode;
        }
    }
    const int zones = in.get<quint16>();
    for (int i = 0; i < zones && in.ok; ++i) {
        in.text();
        in.skip(4 * 4);
        in.skip(in.get<quint16>());
    }
    const int leds = in.get<quint16>();
    for (int i = 0; i < leds && in.ok; ++i) {
        in.text();
        in.skip(4);
    }
    const int colors = in.get<quint16>();
    const QByteArray raw = data.mid(in.at, 4 * qsizetype(colors));
    in.skip(4 * qsizetype(colors));
    if (!in.ok)
        return false;
    desk.leds = colors;
    put<quint32>(desk.restoreColors, quint32(raw.size() + 6));
    put<quint16>(desk.restoreColors, quint16(colors));
    desk.restoreColors += raw;
    return true;
}

void LightShow::deskFrame()
{
    if (m_desks.isEmpty() || m_palette.isEmpty() || m_desk.state() != QAbstractSocket::ConnectedState) {
        m_deskTimer.stop();
        return;
    }
    // A slow device holds the queue up: skip frames instead of piling them up.
    if (m_desk.bytesToWrite() > 64 * 1024)
        return;
    const double dt = m_deskClock.isValid() ? std::min(0.2, m_deskClock.restart() / 1000.0) : 0.0;
    if (!m_deskClock.isValid())
        m_deskClock.start();

    const double ease = 1.0 - std::exp(-dt / 0.7);
    const double wanted = m_playing ? 1.0 : 0.3;
    m_level += (wanted - m_level) * ease;
    bool still = !m_playing && std::abs(wanted - m_level) < 0.004;
    if (m_shown.size() != 3)
        m_shown = QList<QVector3D>(3);
    for (int i = 0; i < 3; ++i) {
        const QVector3D to(m_palette[i].redF(), m_palette[i].greenF(), m_palette[i].blueF());
        m_shown[i] += (to - m_shown[i]) * float(ease);
        still = still && (to - m_shown[i]).length() < 0.006f;
    }
    if (m_playing)
        m_phase = std::fmod(m_phase + dt / 24.0, 1.0);

    for (const Desk &desk : std::as_const(m_desks)) {
        QByteArray body;
        body.reserve(6 + desk.leds * 4);
        put<quint32>(body, quint32(6 + desk.leds * 4));
        put<quint16>(body, quint16(desk.leds));
        for (int i = 0; i < desk.leds; ++i) {
            // The three colours run into each other across the keys and drift along slowly.
            const double at = std::fmod(double(i) / desk.leds + m_phase, 1.0) * 3.0;
            const int from = int(at) % 3;
            const float t = float(at - std::floor(at));
            const float soft = t * t * (3 - 2 * t);
            put<quint32>(body, packed((m_shown[from] * (1 - soft) + m_shown[(from + 1) % 3] * soft) * float(m_level)));
        }
        deskSend(desk.index, kUpdateLeds, body);
    }
    if (still)
        m_deskTimer.stop();
}

void LightShow::deskRestore()
{
    m_deskTimer.stop();
    m_deskClock.invalidate();
    m_level = 0;
    if (m_desk.state() == QAbstractSocket::ConnectedState) {
        for (const Desk &desk : std::as_const(m_desks)) {
            deskSend(desk.index, kUpdateLeds, desk.restoreColors);
            if (!desk.restoreMode.isEmpty())
                deskSend(desk.index, kUpdateMode, desk.restoreMode);
        }
        m_desk.flush();
    }
    m_desks.clear();
}

// --- Room, through a Philips Hue bridge ---

void LightShow::setRoomOn(bool on)
{
    if (m_roomOn == on)
        return;
    m_roomOn = on;
    m_settings.setValue(QStringLiteral("lights/room"), on);
    if (on) {
        if (roomPaired())
            loadRooms();
        else
            findBridge();
    } else {
        m_finding = false;
        m_finder.close();
        m_pairTimer.stop();
        m_roomTimer.stop();
        m_roomStatus.clear();
        restoreRoom();
    }
    emit changed();
}

void LightShow::setRoom(const QString &id)
{
    if (m_room == id)
        return;
    m_room = id;
    m_settings.setValue(QStringLiteral("lights/hueRoom"), id);
    emit changed();
    // The room left behind gets its light back first.
    restoreRoom([this]() { if (m_roomOn && m_playing) m_roomTimer.start(); });
}

void LightShow::forgetBridge()
{
    setRoomOn(false);
    m_hueUser.clear();
    m_hueAddress.clear();
    m_rooms.clear();
    m_room = QStringLiteral("0");
    for (const char *key : {"lights/hueUser", "lights/hueAddress", "lights/hueRoom"})
        m_settings.remove(QLatin1String(key));
    emit changed();
}

void LightShow::reset()
{
    setDeskOn(false);
    forgetBridge();
}

// Asks the home network who is a Hue bridge (multicast DNS), so no website is involved.
void LightShow::findBridge()
{
    setRoomStatus(QStringLiteral("Looking for a Hue bridge"));
    m_finding = true;
    m_findTimeout.start(8000);
    if (!m_testBridge.isEmpty()) {
        tryBridge(m_testBridge);
        return;
    }
    m_finder.close();
    m_finder.bind(QHostAddress::AnyIPv4, 0);
    // One question: PTR _hue._tcp.local, answered straight back to this port.
    static const QByteArray question = QByteArray::fromHex("000000000001000000000000")
        + QByteArray("\x04_hue\x04_tcp\x05local\x00", 17) + QByteArray::fromHex("000c8001");
    for (int delay : {0, 1000, 3000})
        QTimer::singleShot(delay, this, [this]() {
            if (m_finding && m_finder.state() == QAbstractSocket::BoundState)
                m_finder.writeDatagram(question, QHostAddress(QStringLiteral("224.0.0.251")), 5353);
        });
}

void LightShow::tryBridge(const QString &address)
{
    QNetworkReply *reply = m_net.get(QNetworkRequest(QUrl(QStringLiteral("http://%1/api/config").arg(address))));
    connect(reply, &QNetworkReply::finished, this, [this, reply, address]() {
        reply->deleteLater();
        if (!m_finding || !QJsonDocument::fromJson(reply->readAll()).object().contains(QStringLiteral("bridgeid")))
            return;
        m_finding = false;
        m_finder.close();
        m_findTimeout.stop();
        m_hueAddress = address;
        // The bridge moved to another address but still knows this app.
        if (roomPaired()) {
            m_settings.setValue(QStringLiteral("lights/hueAddress"), address);
            loadRooms();
            return;
        }
        setRoomStatus(QStringLiteral("Press the button on your Hue bridge"));
        m_pairTries = 0;
        m_pairTimer.start();
        pair();
    });
}

void LightShow::pair()
{
    if (++m_pairTries > 40) {
        m_pairTimer.stop();
        setRoomStatus(QStringLiteral("The button wasn't pressed"));
        return;
    }
    hue("POST", QString(), {{QStringLiteral("devicetype"), QStringLiteral("yourLyrics#player")}}, [this](const QJsonDocument &doc) {
        const QString user = doc.array().at(0).toObject().value(QStringLiteral("success")).toObject()
                                 .value(QStringLiteral("username")).toString();
        if (user.isEmpty() || !m_pairTimer.isActive())
            return;
        m_pairTimer.stop();
        m_hueUser = user;
        m_settings.setValue(QStringLiteral("lights/hueUser"), user);
        m_settings.setValue(QStringLiteral("lights/hueAddress"), m_hueAddress);
        loadRooms();
    });
}

void LightShow::hue(const QByteArray &verb, const QString &path, const QJsonObject &body,
                    const std::function<void(const QJsonDocument &)> &done)
{
    QNetworkRequest request(QUrl(QStringLiteral("http://%1/api%2").arg(m_hueAddress,
        path.isEmpty() ? QString() : QStringLiteral("/%1%2").arg(m_hueUser, path))));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/json"));
    QNetworkReply *reply = m_net.sendCustomRequest(request, verb,
        body.isEmpty() ? QByteArray() : QJsonDocument(body).toJson(QJsonDocument::Compact));
    connect(reply, &QNetworkReply::finished, this, [reply, done]() {
        reply->deleteLater();
        done(QJsonDocument::fromJson(reply->readAll()));
    });
}

void LightShow::loadRooms()
{
    if (m_roomStatus.isEmpty())
        setRoomStatus(QStringLiteral("Connecting"));
    hue("GET", QStringLiteral("/groups"), {}, [this](const QJsonDocument &doc) {
        if (!m_roomOn)
            return;
        if (doc.isNull()) {
            findBridge();
            return;
        }
        if (doc.isArray()) { // {"error": …}: the bridge has forgotten this app
            m_hueUser.clear();
            m_settings.remove(QStringLiteral("lights/hueUser"));
            findBridge();
            return;
        }
        m_rooms = {QVariantMap{{QStringLiteral("label"), QStringLiteral("Everywhere")}, {QStringLiteral("value"), QStringLiteral("0")}}};
        const QJsonObject groups = doc.object();
        bool known = m_room == QLatin1String("0");
        for (auto it = groups.begin(); it != groups.end(); ++it) {
            const QJsonObject group = it.value().toObject();
            const QString type = group.value(QStringLiteral("type")).toString();
            if (type != QLatin1String("Room") && type != QLatin1String("Zone"))
                continue;
            known = known || it.key() == m_room;
            m_rooms << QVariantMap{{QStringLiteral("label"), group.value(QStringLiteral("name")).toString()}, {QStringLiteral("value"), it.key()}};
        }
        if (!known)
            m_room = QStringLiteral("0");
        m_roomStatus = QStringLiteral("Connected");
        emit changed();
        if (m_playing)
            m_roomTimer.start();
    });
}

void LightShow::lightRoom()
{
    if (!m_roomOn || !roomPaired() || m_palette.isEmpty() || m_rooms.isEmpty())
        return;
    const quint64 turn = ++m_roomTurn;
    hue("GET", QStringLiteral("/groups/") + m_room, {}, [this, turn](const QJsonDocument &group) {
        const QJsonArray members = group.object().value(QStringLiteral("lights")).toArray();
        hue("GET", QStringLiteral("/lights"), {}, [this, turn, members](const QJsonDocument &doc) {
            if (turn != m_roomTurn || !m_roomOn)
                return;
            const QJsonObject lights = doc.object();
            QList<QPair<QString, QJsonObject>> queue;
            for (auto it = lights.begin(); it != lights.end(); ++it) {
                const QJsonObject state = it.value().toObject().value(QStringLiteral("state")).toObject();
                // Only colour lamps that are already on; brightness stays as it is.
                if (!members.contains(it.key()) || !state.value(QStringLiteral("on")).toBool()
                    || !state.contains(QStringLiteral("xy")))
                    continue;
                if (!m_lamps.contains(it.key())) {
                    const bool white = state.value(QStringLiteral("colormode")).toString() == QLatin1String("ct");
                    const QString key = white ? QStringLiteral("ct") : QStringLiteral("xy");
                    m_lamps[it.key()] = {{{key, state.value(key)}, {QStringLiteral("transitiontime"), 10}}};
                }
                queue.append({it.key(), {{QStringLiteral("xy"), toXy(m_palette[int(queue.size() % 3)])},
                                         {QStringLiteral("transitiontime"), 25}}});
            }
            sendLamps(queue, turn, {});
        });
    });
}

// One lamp at a time: the bridge takes about ten changes a second.
void LightShow::sendLamps(QList<QPair<QString, QJsonObject>> queue, quint64 turn, const std::function<void()> &done)
{
    if (queue.isEmpty() || turn != m_roomTurn) {
        if (done)
            done();
        return;
    }
    const auto next = queue.takeFirst();
    hue("PUT", QStringLiteral("/lights/%1/state").arg(next.first), next.second, [this, queue, turn, done](const QJsonDocument &) {
        QTimer::singleShot(60, this, [this, queue, turn, done]() { sendLamps(queue, turn, done); });
    });
}

void LightShow::restoreRoom(const std::function<void()> &done)
{
    QList<QPair<QString, QJsonObject>> queue;
    for (auto it = m_lamps.cbegin(); it != m_lamps.cend(); ++it)
        queue.append({it.key(), it->before});
    m_lamps.clear();
    sendLamps(queue, ++m_roomTurn, done);
}

void LightShow::shutdown()
{
    m_deskRetry.stop();
    if (!m_desks.isEmpty()) {
        deskRestore();
        m_desk.waitForBytesWritten(300);
    }
    if (!m_lamps.isEmpty()) {
        QEventLoop wait;
        QTimer::singleShot(1500, &wait, &QEventLoop::quit);
        restoreRoom([&wait]() { wait.quit(); });
        wait.exec(QEventLoop::ExcludeUserInputEvents);
        ++m_roomTurn;
    }
}
