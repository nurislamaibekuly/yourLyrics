#include "devicesync.h"

#include <QBuffer>
#include <QClipboard>
#include <QCryptographicHash>
#include <QEventLoop>
#include <QDateTime>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QMessageAuthenticationCode>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPasswordDigestor>
#include <QRandomGenerator>
#include <QSysInfo>
#include <QUrl>
#include <QUrlQuery>
#include <QtEndian>

#include <algorithm>
#include <cmath>
#include <cstring>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

#ifndef YOURLYRICS_SYNC_SERVER
#define YOURLYRICS_SYNC_SERVER ""
#endif

namespace {
// No I, L, O or U, which are easy to mistake.
constexpr char kLetters[] = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
constexpr int kCodeLength = 12;
constexpr int kNonce = 16;
constexpr int kTag = 16;
constexpr int kBeatMs = 20000;
constexpr qint64 kGoneMs = 50000;
constexpr qint64 kCommandMs = 8000;

qint64 now() { return QDateTime::currentMSecsSinceEpoch(); }

QByteArray randomBytes(int count)
{
    QByteArray out(count, Qt::Uninitialized);
    for (char &c : out)
        c = char(QRandomGenerator::system()->bounded(256));
    return out;
}

QByteArray json(const QJsonObject &object) { return QJsonDocument(object).toJson(QJsonDocument::Compact); }

QString ownName()
{
#ifdef Q_OS_ANDROID
    return QJniObject::getStaticObjectField("android/os/Build", "MODEL", "Ljava/lang/String;").toString();
#else
    return QSysInfo::machineHostName().section(QLatin1Char('.'), 0, 0).replace(QLatin1Char('-'), QLatin1Char(' '));
#endif
}
}

DeviceSync::DeviceSync(QObject *parent)
    : QObject(parent)
    , m_id(m_settings.value(QStringLiteral("sync/device")).toString())
    , m_name(m_settings.value(QStringLiteral("sync/name")).toString())
    , m_server(m_settings.value(QStringLiteral("sync/server"), QStringLiteral(YOURLYRICS_SYNC_SERVER)).toString())
    , m_code(m_settings.value(QStringLiteral("sync/code")).toString())
{
    if (m_id.size() != 16) {
        m_id = QString::fromLatin1(randomBytes(8).toHex());
        m_settings.setValue(QStringLiteral("sync/device"), m_id);
    }
    if (m_name.isEmpty())
        m_name = ownName();
    m_pool.setMaxThreadCount(4);
    // Changes that come together are sent together.
    m_shareTimer.setSingleShot(true);
    m_shareTimer.setInterval(40);
    connect(&m_shareTimer, &QTimer::timeout, this, [this]() { share(); });
    m_beat.setInterval(kBeatMs);
    connect(&m_beat, &QTimer::timeout, this, [this]() {
        share(true);
        choose();
    });
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, &DeviceSync::poll);
}

DeviceSync::~DeviceSync()
{
    ++m_session;
    m_pool.waitForDone(200);
}

void DeviceSync::begin()
{
    if (!m_code.isEmpty())
        useCode(m_code);
}

// --- Code and key ---

QString DeviceSync::cleanCode(const QString &code)
{
    QString out;
    for (QChar c : code.toUpper()) {
        if (c == QLatin1Char('O')) c = QLatin1Char('0');
        if (c == QLatin1Char('I') || c == QLatin1Char('L')) c = QLatin1Char('1');
        if (c.unicode() < 128 && c.unicode() > 0 && std::strchr(kLetters, c.toLatin1()))
            out += c;
        else if (!c.isSpace() && c != QLatin1Char('-'))
            return {};
    }
    return out.size() == kCodeLength ? out : QString();
}

QString DeviceSync::code() const
{
    return m_code.isEmpty() ? QString() : m_code.mid(0, 4) + QLatin1Char('-') + m_code.mid(4, 4) + QLatin1Char('-') + m_code.mid(8);
}

void DeviceSync::createCode()
{
    QString code;
    for (int i = 0; i < kCodeLength; ++i)
        code += QLatin1Char(kLetters[QRandomGenerator::system()->bounded(32)]);
    useCode(code);
}

bool DeviceSync::join(const QString &code)
{
    const QString clean = cleanCode(code);
    if (clean.isEmpty())
        return false;
    useCode(clean);
    return true;
}

void DeviceSync::useCode(const QString &code)
{
    disconnectRoom();
    m_code = code;
    m_settings.setValue(QStringLiteral("sync/code"), code);
    const QByteArray keys = QPasswordDigestor::deriveKeyPbkdf2(QCryptographicHash::Sha256, code.toLatin1(),
        QByteArrayLiteral("yourLyrics device sync 1"), 60000, 80);
    m_roomName = QString::fromLatin1(keys.left(16).toHex());
    m_cipherKey = keys.mid(16, 32);
    m_macKey = keys.mid(48, 32);
    connectRoom();
    emit changed();
}

void DeviceSync::joinAt(const QString &code, const QString &server)
{
    if (cleanCode(code).isEmpty())
        return;
    if (!server.isEmpty())
        setServer(server);
    join(code);
}

void DeviceSync::openLink(const QUrl &url)
{
    if (url.host() != QLatin1String("join"))
        return;
    const QString code = cleanCode(url.path().mid(1));
    const QUrl server(QUrlQuery(url).queryItemValue(QStringLiteral("server"), QUrl::FullyDecoded));
    if (code.isEmpty() || (!server.isEmpty() && (server.scheme() != QLatin1String("https") || server.host().isEmpty())))
        return;
    const QString address = server.isEmpty() ? QString() : QStringLiteral("https://") + server.host()
        + (server.port() > 0 ? QStringLiteral(":%1").arg(server.port()) : QString());
    if (code != m_code || (!address.isEmpty() && address != m_server))
        emit linkOpened(code, address == m_server ? QString() : address);
}

void DeviceSync::leave()
{
    disconnectRoom();
    m_code.clear();
    m_settings.remove(QStringLiteral("sync/code"));
    m_cipherKey.clear();
    m_macKey.clear();
    m_status.clear();
    emit changed();
}

void DeviceSync::copyCode() const
{
    if (QClipboard *clipboard = QGuiApplication::clipboard())
        clipboard->setText(code());
}

void DeviceSync::setServer(const QString &address)
{
    QString next = address.trimmed();
    while (next.endsWith(QLatin1Char('/')))
        next.chop(1);
    if (!next.isEmpty() && !next.contains(QLatin1String("://")))
        next.prepend(QLatin1String("https://"));
    // Emptied: back to the app's own server.
    const bool own = !next.isEmpty() && next != QLatin1String(YOURLYRICS_SYNC_SERVER);
    if (!own)
        next = QStringLiteral(YOURLYRICS_SYNC_SERVER);
    if (own)
        m_settings.setValue(QStringLiteral("sync/server"), next);
    else
        m_settings.remove(QStringLiteral("sync/server"));
    if (next == m_server) {
        emit changed();
        return;
    }
    disconnectRoom();
    m_server = next;
    if (!m_code.isEmpty())
        connectRoom();
    emit changed();
}

void DeviceSync::setDeviceName(const QString &name)
{
    const QString next = name.trimmed().left(40);
    if (next == m_name)
        return;
    m_name = next.isEmpty() ? ownName() : next;
    if (next.isEmpty())
        m_settings.remove(QStringLiteral("sync/name"));
    else
        m_settings.setValue(QStringLiteral("sync/name"), m_name);
    share(true);
    emit changed();
}

// Counter-mode keystream and tag, both HMAC-SHA256. The tag covers the slot as well, so the
// server can't pass one device's message off as another's.
QByteArray DeviceSync::seal(const QString &slot, const QByteArray &plain) const
{
    const QByteArray nonce = randomBytes(kNonce);
    QByteArray out = plain;
    for (qsizetype block = 0; block * 32 < out.size(); ++block) {
        QByteArray counter(4, Qt::Uninitialized);
        qToBigEndian<quint32>(quint32(block), counter.data());
        const QByteArray stream = QMessageAuthenticationCode::hash(nonce + counter, m_cipherKey, QCryptographicHash::Sha256);
        for (qsizetype i = block * 32, n = std::min<qsizetype>(out.size(), i + 32), k = 0; i < n; ++i, ++k)
            out[i] = char(out[i] ^ stream[k]);
    }
    const QByteArray tag = QMessageAuthenticationCode::hash(slot.toLatin1() + '\n' + nonce + out, m_macKey, QCryptographicHash::Sha256);
    return nonce + out + tag.left(kTag);
}

QByteArray DeviceSync::unseal(const QString &slot, const QByteArray &sealed) const
{
    if (m_macKey.isEmpty() || sealed.size() < kNonce + kTag)
        return {};
    const QByteArray nonce = sealed.left(kNonce);
    QByteArray out = sealed.mid(kNonce, sealed.size() - kNonce - kTag);
    const QByteArray tag = QMessageAuthenticationCode::hash(slot.toLatin1() + '\n' + nonce + out, m_macKey, QCryptographicHash::Sha256).left(kTag);
    quint8 differs = 0;
    for (int i = 0; i < kTag; ++i)
        differs |= quint8(tag[i] ^ sealed[sealed.size() - kTag + i]);
    if (differs)
        return {};
    for (qsizetype block = 0; block * 32 < out.size(); ++block) {
        QByteArray counter(4, Qt::Uninitialized);
        qToBigEndian<quint32>(quint32(block), counter.data());
        const QByteArray stream = QMessageAuthenticationCode::hash(nonce + counter, m_cipherKey, QCryptographicHash::Sha256);
        for (qsizetype i = block * 32, n = std::min<qsizetype>(out.size(), i + 32), k = 0; i < n; ++i, ++k)
            out[i] = char(out[i] ^ stream[k]);
    }
    return out;
}

// --- Connection ---

void DeviceSync::connectRoom()
{
    if (m_active || m_code.isEmpty() || m_backgrounded || !m_player.song)
        return;
    if (m_server.isEmpty()) {
        setStatus(QStringLiteral("Add a server"));
        return;
    }
    m_active = true;
    ++m_session;
    m_after = 0;
    m_failures = 0;
    m_samples.clear();
    m_shared = {};
    m_coverId.clear();
    m_coverSong.clear();
    m_coverKey = 0;
    setStatus(QStringLiteral("Connecting"));
    m_posting.clear();
    m_clockReady = false;
    askTime(8);
    m_beat.start();
    QTimer::singleShot(500, this, [this, session = m_session]() { if (session == m_session) share(true); });
    poll();
}

// One after the other over the same connection: setting a connection up takes far longer one way
// than the other, which would put the clock off.
void DeviceSync::askTime(int times)
{
    const qint64 sent = now();
    request("GET", QStringLiteral("/v1/time"), {}, 8000, [this, sent, times](const Reply &reply) {
        learnClock(QJsonDocument::fromJson(reply.body).object(), sent, now());
        if (times > 1) {
            askTime(times - 1);
            return;
        }
        m_clockReady = true;
        share(true);
    });
}

// One message at a time for each slot, or an older one could arrive last. While one is on its
// way only the newest waits.
void DeviceSync::post(const QString &slot, const QByteArray &plain, int tries)
{
    if (m_posting.contains(slot)) {
        m_posting[slot] = plain;
        return;
    }
    m_posting.insert(slot, {});
    const qint64 sent = now();
    request("POST", QStringLiteral("/v1/r/%1/%2").arg(m_roomName, slot), seal(slot, plain), 15000,
            [this, slot, plain, tries, sent](const Reply &reply) {
        const QByteArray next = m_posting.take(slot);
        if (reply.status == 200 && plain.size() < 4096)
            learnClock(QJsonDocument::fromJson(reply.body).object(), sent, now());
        if (!next.isEmpty())
            post(slot, next);
        else if (reply.status != 200 && tries > 0)
            QTimer::singleShot(1500, this, [this, slot, plain, tries, session = m_session]() {
                if (session == m_session && !m_posting.contains(slot))
                    post(slot, plain, tries - 1);
            });
    });
}

void DeviceSync::disconnectRoom()
{
    if (!m_active)
        return;
    // Says goodbye, so the others don't wait for this device to time out.
    const QString slot = QStringLiteral("s.") + m_id;
    m_goodbye = request("POST", QStringLiteral("/v1/r/%1/%2").arg(m_roomName, slot), seal(slot, json({{QStringLiteral("bye"), true}})), 3000,
                        [](const Reply &) {});
    m_active = false;
    ++m_session;
    m_beat.stop();
    m_retry.stop();
    m_shareTimer.stop();
    m_peers.clear();
    m_leader.clear();
    m_shownState = {};
    m_shownCover.clear();
    if (m_player.isFollowing && m_player.isFollowing())
        m_player.unfollow();
}

void DeviceSync::setBackgrounded(bool backgrounded)
{
    if (m_backgrounded == backgrounded)
        return;
    m_backgrounded = backgrounded;
    if (backgrounded)
        disconnectRoom();
    else
        connectRoom();
}

void DeviceSync::shutdown()
{
    if (!m_active)
        return;
    QEventLoop wait;
    QTimer::singleShot(500, &wait, &QEventLoop::quit);
    disconnectRoom();
    if (m_goodbye)
        connect(m_goodbye, &QNetworkReply::finished, &wait, &QEventLoop::quit);
    wait.exec(QEventLoop::ExcludeUserInputEvents);
}

void DeviceSync::setStatus(const QString &text)
{
    if (m_status == text)
        return;
    m_status = text;
    emit changed();
}

QNetworkReply *DeviceSync::request(const QByteArray &verb, const QString &path, const QByteArray &body, int timeoutMs,
                                   const std::function<void(const Reply &)> &done)
{
    const QUrl url(m_server + path);
    const quint64 session = m_session;
#ifdef Q_OS_ANDROID
    // Qt on Android has no TLS of its own.
    if (url.scheme() == QLatin1String("https")) {
        m_pool.start([this, verb, url, body, timeoutMs, done, session]() {
            Reply reply;
            QJniEnvironment env;
            const QJniObject jVerb = QJniObject::fromString(QString::fromLatin1(verb));
            const QJniObject jUrl = QJniObject::fromString(url.toString(QUrl::FullyEncoded));
            jbyteArray jBody = env->NewByteArray(jsize(body.size()));
            env->SetByteArrayRegion(jBody, 0, jsize(body.size()), reinterpret_cast<const jbyte *>(body.constData()));
            const QJniObject answer = QJniObject::callStaticObjectMethod("com/nurislamaibekuly/yourlyrics/HttpBridge", "send",
                "(Ljava/lang/String;Ljava/lang/String;[BII)[B", jVerb.object<jstring>(), jUrl.object<jstring>(), jBody,
                jint(timeoutMs), jint(4 * 1024 * 1024));
            env->DeleteLocalRef(jBody);
            if (answer.isValid()) {
                auto bytes = answer.object<jbyteArray>();
                QByteArray raw(env->GetArrayLength(bytes), Qt::Uninitialized);
                env->GetByteArrayRegion(bytes, 0, jsize(raw.size()), reinterpret_cast<jbyte *>(raw.data()));
                if (raw.size() >= 4) {
                    reply.status = int(qFromBigEndian<quint32>(raw.constData()));
                    reply.body = raw.mid(4);
                }
            }
            QMetaObject::invokeMethod(this, [this, reply, done, session]() {
                if (session == m_session)
                    done(reply);
            }, Qt::QueuedConnection);
        });
        return nullptr;
    }
#endif
    QNetworkRequest request(url);
    request.setTransferTimeout(timeoutMs);
    request.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral("yourLyrics"));
    request.setHeader(QNetworkRequest::ContentTypeHeader, QStringLiteral("application/octet-stream"));
    QNetworkReply *reply = m_net.sendCustomRequest(request, verb, body);
    connect(reply, &QNetworkReply::finished, this, [this, reply, done, session]() {
        reply->deleteLater();
        if (session == m_session)
            done({reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), reply->readAll()});
    });
    return reply;
}

void DeviceSync::poll()
{
    if (!m_active)
        return;
    request("GET", QStringLiteral("/v1/r/%1?after=%2&me=%3").arg(m_roomName).arg(m_after).arg(m_id), {}, 40000,
            [this](const Reply &reply) {
        const QJsonObject answer = QJsonDocument::fromJson(reply.body).object();
        if (reply.status != 200 || !answer.contains(QStringLiteral("seq"))) {
            m_failures = std::min(m_failures + 1, 6);
            if (m_failures > 1)
                setStatus(QStringLiteral("Can't reach the server"));
            m_retry.start(1000 << (m_failures - 1));
            return;
        }
        if (m_failures > 0) {
            // The server may have started anew, without our cover.
            m_coverKey = 0;
            m_coverId.clear();
            share(true);
        }
        m_failures = 0;
        take(answer);
        poll();
    });
}

void DeviceSync::learnClock(const QJsonObject &answer, qint64 sent, qint64 received)
{
    const double server = answer.value(QStringLiteral("now")).toDouble();
    if (server <= 0)
        return;
    m_samples.append({server - (sent + received) / 2.0, received - sent});
    while (m_samples.size() > 12)
        m_samples.removeFirst();
    // The quickest round trip has the least room for error.
    const double before = m_offset;
    m_offset = std::min_element(m_samples.cbegin(), m_samples.cend(),
        [](const Sample &a, const Sample &b) { return a.trip < b.trip; })->offset;
    // A better clock puts both what is shown and what is shared right.
    if (m_clockReady && std::abs(m_offset - before) > 20) {
        m_shownState = {};
        QTimer::singleShot(0, this, [this, session = m_session]() { if (session == m_session) share(true); });
    }
}

double DeviceSync::serverNow() const { return double(now()) + m_offset; }

// --- What this device plays ---

void DeviceSync::localChanged()
{
    if (m_active)
        m_shareTimer.start();
}

// The position runs by itself; only a jump is news.
void DeviceSync::localMoved()
{
    if (!m_active || !m_shared.valid || m_shareTimer.isActive() || m_player.isFollowing())
        return;
    const Song song = m_player.song();
    const double expected = m_shared.position + (m_shared.playing ? (double(now()) - m_sharedAt) / 1000.0 : 0.0);
    if (song.valid && std::abs(song.position - expected) > 0.4)
        m_shareTimer.start();
}

void DeviceSync::share(bool force)
{
    if (!m_active)
        return;
    const Song song = m_player.song();
    Song still = song, last = m_shared;
    const double expected = last.position + (last.playing ? (double(now()) - m_sharedAt) / 1000.0 : 0.0);
    const bool moved = std::abs(song.position - expected) > 0.4;
    still.position = last.position = 0;
    if (!force && still == last && !moved) {
        shareCover();
        choose();
        return;
    }
    if (song.playing && (!m_shared.playing || !m_since))
        m_since = qint64(serverNow());
    if (!song.playing && m_shared.playing)
        m_stopped = qint64(serverNow());
    m_shared = song;
    m_sharedAt = double(now());
    shareCover();

    QJsonObject state{{QStringLiteral("n"), m_name}, {QStringLiteral("on"), song.valid},
                      {QStringLiteral("sent"), serverNow()}};
    if (song.valid) {
        state.insert(QStringLiteral("t"), song.title);
        state.insert(QStringLiteral("a"), song.artist);
        state.insert(QStringLiteral("al"), song.album);
        state.insert(QStringLiteral("d"), song.duration);
        state.insert(QStringLiteral("p"), song.position);
        state.insert(QStringLiteral("at"), serverNow());
        state.insert(QStringLiteral("pl"), song.playing);
        state.insert(QStringLiteral("since"), double(m_since));
        state.insert(QStringLiteral("c"), m_coverId);
    }
    const QString slot = QStringLiteral("s.") + m_id;
    post(slot, json(state));
    choose();
}

void DeviceSync::shareCover()
{
    if (!m_shared.valid || !m_player.cover)
        return;
    const QImage cover = m_player.cover();
    if (cover.isNull() || cover.cacheKey() == m_coverKey)
        return;
    m_coverKey = cover.cacheKey();
    QByteArray bytes;
    const QImage small = cover.scaled(480, 480, Qt::KeepAspectRatio, Qt::SmoothTransformation).convertToFormat(QImage::Format_RGB888);
    for (int quality : {84, 65, 40}) {
        bytes.clear();
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::WriteOnly);
        small.save(&buffer, "JPG", quality);
        if (bytes.size() < 90 * 1024)
            break;
    }
    const QString id = QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex().left(16));
    if (id == m_coverId || bytes.size() >= 90 * 1024)
        return;
    m_coverId = id;
    const QString slot = QStringLiteral("c.") + m_id;
    post(slot, id.toLatin1() + bytes);
    // The state names the cover it goes with.
    QTimer::singleShot(0, this, [this, session = m_session]() { if (session == m_session) share(true); });
}

// --- What the others play ---

void DeviceSync::take(const QJsonObject &answer)
{
    m_after = qint64(answer.value(QStringLiteral("seq")).toDouble());
    const QJsonArray slots_ = answer.value(QStringLiteral("slots")).toArray();
    for (const QJsonValue &value : slots_) {
        const QString slot = value.toObject().value(QStringLiteral("slot")).toString();
        const QByteArray plain = unseal(slot, QByteArray::fromBase64(value.toObject().value(QStringLiteral("data")).toString().toLatin1()));
        const QString id = slot.mid(2);
        if (plain.isEmpty() || id == m_id)
            continue;
        if (slot.startsWith(QLatin1Char('c'))) {
            m_peers[id].coverId = QString::fromLatin1(plain.left(16));
            m_peers[id].cover = plain.mid(16);
            continue;
        }
        const QJsonObject message = QJsonDocument::fromJson(plain).object();
        if (slot.startsWith(QLatin1Char('s'))) {
            if (message.value(QStringLiteral("bye")).toBool()) {
                m_peers.remove(id);
                continue;
            }
            // Left over from a device that is long gone.
            if (serverNow() - message.value(QStringLiteral("sent")).toDouble() > double(kGoneMs)) {
                m_peers.remove(id);
                continue;
            }
            Peer &peer = m_peers[id];
            peer.state = message;
            peer.name = message.value(QStringLiteral("n")).toString().left(40);
            peer.heard = now();
        } else {
            for (const QJsonValue &entry : message.value(QStringLiteral("list")).toArray()) {
                const QJsonObject command = entry.toObject();
                const QString key = command.value(QStringLiteral("id")).toString();
                if (command.value(QStringLiteral("to")).toString() != m_id || m_doneCommands.contains(key)
                    || std::abs(serverNow() - command.value(QStringLiteral("at")).toDouble()) > double(kCommandMs)
                    || m_player.isFollowing())
                    continue;
                m_doneCommands.append(key);
                while (m_doneCommands.size() > 64)
                    m_doneCommands.removeFirst();
                m_player.command(command.value(QStringLiteral("do")).toString(), command.value(QStringLiteral("value")).toDouble());
            }
        }
    }
    choose();
}

void DeviceSync::choose()
{
    if (!m_active)
        return;
    const qint64 time = now();
    for (auto it = m_peers.begin(); it != m_peers.end();)
        it = it->heard > 0 && time - it->heard > kGoneMs ? m_peers.erase(it) : std::next(it);

    // Playing here, on this device itself, comes before anything else.
    const Song own = m_player.song();
    QString next;
    if (!own.playing) {
        double best = -1;
        for (auto it = m_peers.cbegin(); it != m_peers.cend(); ++it) {
            const QJsonObject &s = it->state;
            if (!s.value(QStringLiteral("on")).toBool())
                continue;
            const bool plays = s.value(QStringLiteral("pl")).toBool();
            // With a paused song of its own, this device only follows what started after it.
            if (own.valid && (!plays || s.value(QStringLiteral("since")).toDouble() <= double(m_stopped)))
                continue;
            const double rank = s.value(QStringLiteral("since")).toDouble() + (plays ? 1e15 : 0) + (it.key() == m_leader ? 1e14 : 0);
            if (rank > best) {
                best = rank;
                next = it.key();
            }
        }
    }
    const bool other = next != m_leader || (!next.isEmpty() && !m_player.isFollowing());
    m_leader = next;
    if (next.isEmpty()) {
        m_shownState = {};
        m_shownCover.clear();
        if (m_player.isFollowing())
            m_player.unfollow();
    } else {
        if (other) {
            m_shownState = {};
            m_shownCover.clear();
        }
        show(next);
    }
    const auto there = others();
    m_status = !next.isEmpty() ? QStringLiteral("Following %1").arg(following())
        : there.isEmpty() ? (m_after > 0 ? QStringLiteral("Waiting for another device") : m_status)
        : there.size() == 1 ? QStringLiteral("Connected to %1").arg(there.first())
        : QStringLiteral("Connected to %1 devices").arg(there.size());
    emit changed();
}

void DeviceSync::show(const QString &id)
{
    const Peer &peer = m_peers[id];
    const QString wanted = peer.state.value(QStringLiteral("c")).toString();
    const bool hasCover = !wanted.isEmpty() && wanted == peer.coverId;
    QJsonObject same = peer.state;
    same.remove(QStringLiteral("sent"));
    if (same == m_shownState && (!hasCover || m_shownCover == wanted))
        return;
    m_shownState = same;
    m_shownCover = hasCover ? wanted : QString();
    const QJsonObject &s = peer.state;
    const bool playing = s.value(QStringLiteral("pl")).toBool();
    double position = s.value(QStringLiteral("p")).toDouble();
    if (playing)
        position += std::max(0.0, serverNow() - s.value(QStringLiteral("at")).toDouble()) / 1000.0;
    m_player.follow({{QStringLiteral("title"), s.value(QStringLiteral("t")).toString()},
                     {QStringLiteral("artist"), s.value(QStringLiteral("a")).toString()},
                     {QStringLiteral("album"), s.value(QStringLiteral("al")).toString()},
                     {QStringLiteral("duration"), s.value(QStringLiteral("d")).toDouble()},
                     {QStringLiteral("position"), position},
                     {QStringLiteral("playing"), playing},
                     {QStringLiteral("cover"), hasCover ? peer.cover : QByteArray()}});
}

void DeviceSync::sendCommand(const QString &name, double value)
{
    if (!m_active || m_leader.isEmpty())
        return;
    // The last few go together, so quick presses don't replace each other.
    m_commands.append(QJsonObject{{QStringLiteral("id"), QString::fromLatin1(randomBytes(8).toHex())},
                                  {QStringLiteral("to"), m_leader}, {QStringLiteral("do"), name},
                                  {QStringLiteral("value"), value}, {QStringLiteral("at"), serverNow()}});
    while (m_commands.size() > 8)
        m_commands.removeFirst();
    const QString slot = QStringLiteral("k.") + m_id;
    post(slot, json({{QStringLiteral("list"), m_commands}}));
}

QStringList DeviceSync::others() const
{
    QStringList names;
    for (const Peer &peer : m_peers)
        if (peer.heard > 0)
            names << peer.name;
    names.sort();
    return names;
}

QString DeviceSync::following() const
{
    return m_leader.isEmpty() ? QString() : m_peers.value(m_leader).name;
}
