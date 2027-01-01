#include "mediaremotebackend.h"
#include "artworkprovider.h"
#include "mediasources.h"
#include "songfiles.h"
#include "systemvolume.h"
#include "lyrics/lyricsparser.h"
#if defined(Q_OS_WIN)
#include "windowsmediasession.h"
#elif defined(Q_OS_LINUX)
#include "linuxmediasession.h"
#endif

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonValue>
#include <QSet>
#include <QSettings>

#include <algorithm>
#include <cmath>
#include <utility>

namespace {

const QString kChosenSourceKey = QStringLiteral("media/source");
const QString kChosenSourceNameKey = QStringLiteral("media/sourceName");
const QString kPerlPath = QStringLiteral("/usr/bin/perl");

const QSet<QString> &transientSameTrackKeys()
{
    static const QSet<QString> keys{
        QStringLiteral("durationMicros"),
        QStringLiteral("duration"),
        QStringLiteral("elapsedTimeMicros"),
        QStringLiteral("elapsedTime"),
        QStringLiteral("artworkData"),
        QStringLiteral("artworkMimeType"),
        QStringLiteral("bundleIdentifier"),
    };
    return keys;
}

bool finiteDouble(const QJsonValue &v, double &out)
{
    if (!v.isDouble())
        return false;
    const double d = v.toDouble();
    if (!std::isfinite(d))
        return false;
    out = d;
    return true;
}

bool payloadSeconds(const QJsonObject &payload, const QString &key, double &out)
{
    double micros = 0.0;
    if (finiteDouble(payload.value(key + QStringLiteral("Micros")), micros)) {
        out = micros / 1000000.0;
        return true;
    }
    return finiteDouble(payload.value(key), out);
}

bool parseTimestampSeconds(const QJsonValue &v, double &out)
{
    double num = 0.0;
    if (finiteDouble(v, num)) {
        out = num > 1e12 ? num / 1000.0 : num;
        return true;
    }
    if (!v.isString())
        return false;
    const QString s = v.toString();
    const QDateTime dt = QDateTime::fromString(s, Qt::ISODateWithMs);
    if (dt.isValid()) {
        out = static_cast<double>(dt.toMSecsSinceEpoch()) / 1000.0;
        return true;
    }
    const QDateTime dt2 = QDateTime::fromString(s, Qt::ISODate);
    if (dt2.isValid()) {
        out = static_cast<double>(dt2.toMSecsSinceEpoch()) / 1000.0;
        return true;
    }
    bool ok = false;
    const double parsed = s.toDouble(&ok);
    if (ok && std::isfinite(parsed)) {
        out = parsed;
        return true;
    }
    return false;
}

double resolvePlaybackRate(const QJsonObject &payload)
{
    if (!payload.value(QStringLiteral("playing")).toBool(false))
        return 0.0;
    double rate = 0.0;
    if (finiteDouble(payload.value(QStringLiteral("playbackRate")), rate) && rate > 0.0)
        return rate;
    return 1.0;
}

bool payloadHasMedia(const QJsonObject &payload)
{
    const QJsonValue t = payload.value(QStringLiteral("title"));
    return t.isString() && !t.toString().isEmpty();
}

} // namespace

bool MediaRemoteBackend::isAdapterAvailable(QString *scriptOut, QString *frameworkOut)
{
#if defined(Q_OS_WIN)
    Q_UNUSED(scriptOut);
    Q_UNUSED(frameworkOut);
    return QFile::exists(QStringLiteral(":/windows-media/smtc.ps1"));
#elif defined(Q_OS_LINUX)
    Q_UNUSED(scriptOut);
    Q_UNUSED(frameworkOut);
    return true;
#elif !defined(Q_OS_MACOS)
    Q_UNUSED(scriptOut);
    Q_UNUSED(frameworkOut);
    return false;
#else
    const QString appDir = QCoreApplication::applicationDirPath();
    const QStringList candidates = {
        // Bundled inside yourLyrics.app/Contents/Resources/vendor/mediaremote-adapter
        QDir::cleanPath(appDir + QStringLiteral("/../Resources/vendor/mediaremote-adapter")),
        // Build directory inside build/yourLyrics.app/Contents/MacOS -> repo root vendor/
        QDir::cleanPath(appDir + QStringLiteral("/../../../../vendor/mediaremote-adapter")),
        // Running directly from repo root
        QDir::cleanPath(QDir::currentPath() + QStringLiteral("/vendor/mediaremote-adapter")),
    };

    for (const QString &root : candidates) {
        const QString script = root + QStringLiteral("/mediaremote-adapter.pl");
        const QString framework = root + QStringLiteral("/MediaRemoteAdapter.framework");
        if (QFileInfo::exists(script) && QFileInfo::exists(framework)) {
            if (scriptOut)
                *scriptOut = script;
            if (frameworkOut)
                *frameworkOut = framework;
            return true;
        }
    }
    return false;
#endif
}

MediaRemoteBackend::MediaRemoteBackend(ArtworkImageProvider *artworkProvider, QObject *parent)
    : QObject(parent)
    , m_artworkProvider(artworkProvider)
    , m_lyricsProvider(this)
{
    m_systemVolume = new SystemVolume(this);
    const auto syncVolume = [this]() {
        if (m_systemVolume->available())
            m_volume = m_systemVolume->value();
        emit volumeChanged();
    };
    connect(m_systemVolume, &SystemVolume::changed, this, syncVolume);
    syncVolume();
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia = std::make_unique<DesktopMediaSession>();
    connect(m_desktopMedia.get(), &DesktopMediaSession::sourcesChanged, this, &MediaRemoteBackend::setSources);
    connect(m_desktopMedia.get(), &DesktopMediaSession::snapshotReceived, this, [this](const QJsonObject &payload) {
        const bool available = payloadHasMedia(payload) && payload.value(QStringLiteral("canControl")).toBool(true);
        const bool changed = available != m_controlsAvailable;
        m_controlsAvailable = available;
        handleStreamEvent({{QStringLiteral("type"), QStringLiteral("data")},
                           {QStringLiteral("payload"), payload}});
        if (changed)
            emit controlsChanged();
    });
#else
    isAdapterAvailable(&m_scriptPath, &m_frameworkPath);
    m_mediaSources = new MediaSources(this);
    connect(m_mediaSources, &MediaSources::sourcesChanged, this, &MediaRemoteBackend::setSources);
    connect(m_mediaSources, &MediaSources::songChanged, this, &MediaRemoteBackend::onChosenSong);
    connect(m_mediaSources, &MediaSources::lost, this, [this]() {
        followFrontApp();
        emit sourcesChanged();
    });
#endif
    m_chosenSource = QSettings().value(kChosenSourceKey).toString();
    m_chosenSourceName = QSettings().value(kChosenSourceNameKey).toString();
    m_clock.start();

    connect(&m_lyricsProvider, &LyricsProvider::lyricsResolved,
            this, &MediaRemoteBackend::onLyricsResolved);

    m_tickTimer.setInterval(100);
    m_tickTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_tickTimer, &QTimer::timeout, this, &MediaRemoteBackend::tick);
    m_tickTimer.start();
}

double MediaRemoteBackend::artworkLean() const
{
    return m_artworkProvider ? m_artworkProvider->lean(artwork()) : 0;
}

MediaRemoteBackend::~MediaRemoteBackend()
{
    stop();
}

void MediaRemoteBackend::start()
{
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_stopping = false;
    m_desktopMedia->follow(m_chosenSource);
    m_desktopMedia->start();
    return;
#endif
    if (m_streamProcess || m_scriptPath.isEmpty() || m_frameworkPath.isEmpty())
        return;

    m_stopping = false;
    m_streamProcess = new QProcess(this);
    m_streamProcess->setProgram(kPerlPath);
    m_streamProcess->setArguments({
        m_scriptPath,
        m_frameworkPath,
        QStringLiteral("stream"),
        QStringLiteral("--micros"),
    });

    connect(m_streamProcess, &QProcess::started, this, [this]() {
        if (!m_stopping && !m_controlsAvailable) {
            m_controlsAvailable = true;
            emit controlsChanged();
        }
    });
    connect(m_streamProcess, &QProcess::readyReadStandardOutput, this, &MediaRemoteBackend::handleStdout);
    connect(m_streamProcess, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this](int, QProcess::ExitStatus) {
        if (m_controlsAvailable) {
            m_controlsAvailable = false;
            emit controlsChanged();
        }
        if (m_streamProcess) {
            m_streamProcess->deleteLater();
            m_streamProcess = nullptr;
        }
        if (!m_stopping) {
            m_remoteState = QJsonObject();
            m_hasSeenMedia = false;
            publishIdle();
        }
    });

    m_streamProcess->start(QIODevice::ReadOnly);
    seedFromGet();
    m_mediaSources->follow(m_chosenSource);
}

void MediaRemoteBackend::stop()
{
    m_stopping = true;
    m_hasPendingSeek = false;
    m_anchor = PlaybackAnchor{};
    m_lyricsProvider.cancel();
    m_lyricsRequestId = 0;
    m_lyricsLoading = false;

#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->stop();
    m_controlsAvailable = false;
#endif
    auto killProc = [](QProcess *&proc) {
        if (!proc)
            return;
        proc->disconnect();
        if (proc->state() != QProcess::NotRunning) {
            proc->terminate();
            if (!proc->waitForFinished(300))
                proc->kill();
        }
        proc->deleteLater();
        proc = nullptr;
    };

    if (m_mediaSources)
        m_mediaSources->stop();
    m_onChosenSource = false;
    killProc(m_streamProcess);
    killProc(m_seedProcess);
    killProc(m_seekProcess);
}

bool MediaRemoteBackend::sourcesSupported() const
{
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    return true;
#else
    return m_mediaSources && m_mediaSources->supported();
#endif
}

void MediaRemoteBackend::watchSources(bool watch)
{
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->setWatching(watch);
#else
    m_mediaSources->setWatching(watch);
#endif
}

void MediaRemoteBackend::chooseSource(const QString &id)
{
    if (id == m_chosenSource)
        return;
    qInfo() << "[sources] following" << (id.isEmpty() ? QStringLiteral("the front app") : id);
    m_chosenSource = id;
    m_chosenSourceName.clear();
    for (const QVariant &source : std::as_const(m_sources)) {
        if (source.toMap().value(QStringLiteral("id")).toString() == id)
            m_chosenSourceName = source.toMap().value(QStringLiteral("name")).toString();
    }
    QSettings settings;
    if (id.isEmpty()) {
        settings.remove(kChosenSourceKey);
        settings.remove(kChosenSourceNameKey);
    } else {
        settings.setValue(kChosenSourceKey, id);
        settings.setValue(kChosenSourceNameKey, m_chosenSourceName);
    }
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->follow(id);
#else
    // Keep showing this app's song until the new one answers.
    m_mediaSources->follow(id);
    if (id.isEmpty())
        followFrontApp();
#endif
    emit sourcesChanged();
}

void MediaRemoteBackend::setSources(const QVariantList &sources)
{
    if (sources == m_sources)
        return;
    m_sources = sources;
    emit sourcesChanged();
}

void MediaRemoteBackend::onChosenSong(const QString &id, const QJsonObject &song)
{
    if (m_stopping || id != m_chosenSource)
        return;
    if (!payloadHasMedia(song)) {
        followFrontApp();
        return;
    }
    if (!m_onChosenSource) {
        m_onChosenSource = true;
        m_hasPendingSeek = false;
        m_awaitingPauseConfirm = false;
        m_anchor = PlaybackAnchor{};
    }
    handleStreamEvent({{QStringLiteral("type"), QStringLiteral("data")},
                       {QStringLiteral("diff"), false},
                       {QStringLiteral("payload"), song}});
}

// macOS: back to the app the system has in front, which is nothing at all when no app plays.
void MediaRemoteBackend::followFrontApp()
{
    if (!m_onChosenSource || m_stopping)
        return;
    m_onChosenSource = false;
    m_hasSeenMedia = false;
    m_awaitingPauseConfirm = false;
    m_remoteState = QJsonObject();
    m_anchor = PlaybackAnchor{};
    // The stream only sends changes, and it was ignored so far: start it over.
    if (m_streamProcess) {
        m_streamProcess->disconnect();
        m_streamProcess->kill();
        connect(m_streamProcess, &QProcess::finished, m_streamProcess, &QObject::deleteLater);
        m_streamProcess = nullptr;
        m_stdoutBuffer.clear();
    }
    start();
    QTimer::singleShot(1500, this, [this]() {
        if (!m_onChosenSource && !m_hasSeenMedia && !m_stopping)
            publishIdle();
    });
}

void MediaRemoteBackend::reloadProviderLyrics()
{
    if (m_lyricsLocal || m_lyricsTrackIdentity.isEmpty())
        return;
    m_lyricsTrackIdentity.clear();
    requestLyricsIfNeeded(m_title, m_artist, m_album, m_duration);
}

void MediaRemoteBackend::refresh()
{
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    if (!m_stopping)
        m_desktopMedia->refresh();
    return;
#endif
    if (m_stopping || m_scriptPath.isEmpty() || m_frameworkPath.isEmpty())
        return;
    if (m_onChosenSource) {
        m_anchor = PlaybackAnchor{};
        m_mediaSources->repeat();
        return;
    }

    auto *child = new QProcess(this);
    child->setProgram(kPerlPath);
    child->setArguments({
        m_scriptPath,
        m_frameworkPath,
        QStringLiteral("get"),
        QStringLiteral("--micros"),
    });

    connect(child, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, child](int exitCode, QProcess::ExitStatus status) {
        const QByteArray out = child->readAllStandardOutput();
        child->deleteLater();
        if (m_stopping || m_onChosenSource)
            return;
        if (exitCode != 0 || status != QProcess::NormalExit || out.isEmpty())
            return;
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(out, &err);
        if (err.error != QJsonParseError::NoError || !doc.isObject())
            return;
        m_anchor = PlaybackAnchor{};
        QJsonObject ev;
        ev.insert(QStringLiteral("type"), QStringLiteral("data"));
        ev.insert(QStringLiteral("diff"), false);
        ev.insert(QStringLiteral("payload"), doc.object());
        handleStreamEvent(ev);
    });

    child->start(QIODevice::ReadOnly);
}

void MediaRemoteBackend::seedFromGet()
{
    if (m_seedProcess || m_stopping)
        return;

    const quint64 startRev = m_streamEventRevision;
    auto *child = new QProcess(this);
    m_seedProcess = child;
    child->setProgram(kPerlPath);
    child->setArguments({
        m_scriptPath,
        m_frameworkPath,
        QStringLiteral("get"),
        QStringLiteral("--micros"),
    });

    connect(child, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, child, startRev](int exitCode, QProcess::ExitStatus status) {
        if (m_seedProcess == child)
            m_seedProcess = nullptr;
        const QByteArray out = child->readAllStandardOutput();
        child->deleteLater();
        if (m_stopping || exitCode != 0 || status != QProcess::NormalExit || out.isEmpty())
            return;
        if (m_onChosenSource || m_streamEventRevision != startRev || m_hasSeenMedia)
            return;
        QJsonParseError err;
        const QJsonDocument doc = QJsonDocument::fromJson(out, &err);
        if (err.error != QJsonParseError::NoError || !doc.isObject())
            return;
        QJsonObject ev;
        ev.insert(QStringLiteral("type"), QStringLiteral("data"));
        ev.insert(QStringLiteral("diff"), false);
        ev.insert(QStringLiteral("payload"), doc.object());
        handleStreamEvent(ev);
    });

    child->start(QIODevice::ReadOnly);
}

void MediaRemoteBackend::handleStdout()
{
    if (!m_streamProcess)
        return;
    m_stdoutBuffer.append(m_streamProcess->readAllStandardOutput());
    int nl = -1;
    while ((nl = m_stdoutBuffer.indexOf('\n')) >= 0) {
        const QByteArray line = m_stdoutBuffer.left(nl);
        m_stdoutBuffer.remove(0, nl + 1);
        // The front app may be another one than the app picked here.
        if (!m_onChosenSource)
            handleLine(line);
    }
}

void MediaRemoteBackend::handleLine(const QByteArray &line)
{
    const QByteArray trimmed = line.trimmed();
    if (trimmed.isEmpty())
        return;
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(trimmed, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return;
    handleStreamEvent(doc.object());
}

QJsonObject MediaRemoteBackend::mergePayload(const QJsonObject &payload) const
{
    QJsonObject next = m_remoteState;
    bool changedTrack = false;
    static const QStringList trackKeys = {
        QStringLiteral("title"),
        QStringLiteral("artist"),
        QStringLiteral("album"),
        QStringLiteral("bundleIdentifier"),
    };
    for (const QString &key : trackKeys) {
        if (payload.contains(key) && !payload.value(key).isNull() && !payload.value(key).isUndefined()
            && payload.value(key) != m_remoteState.value(key)) {
            changedTrack = true;
            break;
        }
    }
    const bool stayingOnTrack = !changedTrack && payloadHasMedia(m_remoteState)
        && (!payload.contains(QStringLiteral("title")) || payloadHasMedia(payload));

    if (changedTrack && !payload.contains(QStringLiteral("artworkData"))) {
        next.remove(QStringLiteral("artworkData"));
        next.remove(QStringLiteral("artworkMimeType"));
    }

    const QSet<QString> &transient = transientSameTrackKeys();
    const QString existingArt = m_remoteState.value(QStringLiteral("artworkData")).toString();

    for (auto it = payload.constBegin(); it != payload.constEnd(); ++it) {
        const QString &key = it.key();
        const QJsonValue &val = it.value();
        if (val.isNull() || val.isUndefined()) {
            if (!(stayingOnTrack && transient.contains(key)))
                next.remove(key);
        } else if (stayingOnTrack
                   && (key == QLatin1String("artworkData") || key == QLatin1String("artworkMimeType"))
                   && !existingArt.isEmpty()) {
            // Preserve existing decoded cover on same track across pause/resume.
        } else {
            next.insert(key, val);
        }
    }
    return next;
}

void MediaRemoteBackend::handleStreamEvent(const QJsonObject &event)
{
    if (event.value(QStringLiteral("type")).toString() != QLatin1String("data"))
        return;
    if (!event.value(QStringLiteral("payload")).isObject())
        return;
    const QJsonObject payload = event.value(QStringLiteral("payload")).toObject();
    const bool isDiff = event.value(QStringLiteral("diff")).toBool(false);

    // Ignore empty initial handshake emitted before MediaRemote responds.
    if (!isDiff && payload.isEmpty())
        return;

    ++m_streamEventRevision;
    m_remoteState = isDiff ? mergePayload(payload) : payload;

    if (!payloadHasMedia(m_remoteState)) {
        if (m_hasSeenMedia) {
            m_hasSeenMedia = false;
            publishIdle();
        }
        return;
    }

    m_hasSeenMedia = true;
    double tmp = 0.0;
    const bool hasElapsedSample = !isDiff
        || finiteDouble(payload.value(QStringLiteral("elapsedTimeMicros")), tmp)
        || finiteDouble(payload.value(QStringLiteral("elapsedTime")), tmp);
    publishPayload(m_remoteState, hasElapsedSample, isDiff);
}

double MediaRemoteBackend::computeCurrentPosition(const QJsonObject &payload,
                                                  double nowSec,
                                                  bool hasElapsedSample,
                                                  bool isDiff)
{
    double elapsed = 0.0;
    payloadSeconds(payload, QStringLiteral("elapsedTime"), elapsed);
    double dur = 0.0;
    const bool hasDur = payloadSeconds(payload, QStringLiteral("duration"), dur);
    const double rate = resolvePlaybackRate(payload);

    double timestamp = 0.0;
    bool hasTimestamp = false;
    double tsMicros = 0.0;
    if (finiteDouble(payload.value(QStringLiteral("timestampEpochMicros")), tsMicros)) {
        timestamp = tsMicros / 1000000.0;
        hasTimestamp = true;
    } else {
        hasTimestamp = parseTimestampSeconds(payload.value(QStringLiteral("timestamp")), timestamp);
    }

    const QString trackKey = payload.value(QStringLiteral("bundleIdentifier")).toString()
        + QLatin1Char('\x1f') + payload.value(QStringLiteral("title")).toString()
        + QLatin1Char('\x1f') + payload.value(QStringLiteral("artist")).toString()
        + QLatin1Char('\x1f') + payload.value(QStringLiteral("album")).toString();

    const double expected = m_anchor.valid
        ? (m_anchor.position + std::max(0.0, nowSec - m_anchor.at) * m_anchor.rate)
        : 0.0;

    const bool playing = payload.value(QStringLiteral("playing")).toBool(false);
    double rawRate = -1.0;
    const bool rateExplicitZero = finiteDouble(payload.value(QStringLiteral("playbackRate")), rawRate)
        && rawRate == 0.0;

    const double sampled = (playing && !rateExplicitZero && hasTimestamp && nowSec > timestamp)
        ? (elapsed + (nowSec - timestamp) * rate)
        : elapsed;

    const bool laggingConfirmation = isDiff
        && m_anchor.valid
        && m_anchor.trackKey == trackKey
        && playing
        && m_anchor.rate > 0.0
        && elapsed >= m_anchor.elapsed
        && hasTimestamp
        && m_anchor.hasTimestamp
        && timestamp >= m_anchor.timestamp
        && (nowSec - m_anchor.at) < 3.0
        && expected > sampled
        && (expected - sampled) < 2.5;

    const bool sameSample = m_anchor.valid && m_anchor.trackKey == trackKey
        && (!hasElapsedSample
            || laggingConfirmation
            || (m_anchor.elapsed == elapsed && m_anchor.hasTimestamp == hasTimestamp && m_anchor.timestamp == timestamp));

    double pos = sameSample ? expected : sampled;
    // A fresh sample of the same playing track that only disagrees by a few
    // hundred ms is polling noise; snapping to it makes the lyrics jitter.
    if (!sameSample && m_anchor.valid && m_anchor.trackKey == trackKey && playing
        && m_anchor.rate > 0.0 && std::abs(sampled - expected) < 0.3)
        pos = expected;
    // Pausing here freezes the position on the spot. The confirmation from the player
    // carries its own, slightly different, elapsed time: keep the position the person saw.
    if (m_awaitingPauseConfirm && !playing && m_anchor.valid && m_anchor.trackKey == trackKey) {
        if (std::abs(sampled - m_anchorPosition) < 3.0)
            pos = m_anchorPosition;
        m_awaitingPauseConfirm = false;
    } else if (playing) {
        m_awaitingPauseConfirm = false;
    }
    pos = std::max(0.0, pos);
    if (hasDur && dur > 0.0)
        pos = std::min(pos, dur);

    m_anchor = {true, trackKey, elapsed, hasTimestamp, timestamp, pos, nowSec, rate};
    return pos;
}

void MediaRemoteBackend::follow(const QVariantMap &song)
{
    if (!m_following) {
        m_following = true;
        m_awaitingPauseConfirm = false;
        emit controlsChanged();
    }
    const bool playing = song.value(QStringLiteral("playing")).toBool();
    const bool sameSong = song.value(QStringLiteral("title")).toString() == m_title
        && song.value(QStringLiteral("artist")).toString() == m_artist;
    const QByteArray cover = song.value(QStringLiteral("cover")).toByteArray();
    QJsonObject payload{
        {QStringLiteral("title"), song.value(QStringLiteral("title")).toString()},
        {QStringLiteral("artist"), song.value(QStringLiteral("artist")).toString()},
        {QStringLiteral("album"), song.value(QStringLiteral("album")).toString()},
        {QStringLiteral("duration"), song.value(QStringLiteral("duration")).toDouble()},
        {QStringLiteral("elapsedTime"), song.value(QStringLiteral("position")).toDouble()},
        {QStringLiteral("playing"), playing},
        {QStringLiteral("playbackRate"), playing ? 1.0 : 0.0},
    };
    // The cover comes a moment after the song.
    if (!cover.isEmpty())
        payload.insert(QStringLiteral("artworkData"), QString::fromLatin1(cover.toBase64()));
    else if (sameSong && !m_lastArtworkBase64.isEmpty())
        payload.insert(QStringLiteral("artworkData"), m_lastArtworkBase64);
    // Exact, without the smoothing that a local player's samples need.
    m_anchor = {};
    m_applyingFollow = true;
    publishPayload(payload, true, false);
    m_applyingFollow = false;
}

void MediaRemoteBackend::unfollow()
{
    if (!m_following)
        return;
    m_following = false;
    m_anchor = {};
    emit controlsChanged();
    const QJsonObject own = std::exchange(m_ownPayload, {});
    if (own.isEmpty())
        publishIdle();
    else
        publishPayload(own, true, false);
}

void MediaRemoteBackend::publishPayload(const QJsonObject &payload, bool hasElapsedSample, bool isDiff)
{
    if (m_following && !m_applyingFollow) {
        if (!payload.value(QStringLiteral("playing")).toBool(false)) {
            m_ownPayload = payload;
            return;
        }
        // Something plays here now: this device takes over.
        m_following = false;
        m_anchor = {};
        hasElapsedSample = true;
        isDiff = false;
        emit controlsChanged();
    }
    if (!m_applyingFollow)
        m_ownPayload = payload;
    const double nowSec = static_cast<double>(QDateTime::currentMSecsSinceEpoch()) / 1000.0;
    const QString nextTitle = payload.value(QStringLiteral("title")).toString();
    const QString nextArtist = payload.value(QStringLiteral("artist")).toString();
    const QString nextAlbum = payload.value(QStringLiteral("album")).toString();
    const QString nextSource = payload.value(QStringLiteral("bundleIdentifier")).toString();

    double nextDur = 0.0;
    if (payloadSeconds(payload, QStringLiteral("duration"), nextDur))
        nextDur = std::max(0.0, nextDur);
    else
        nextDur = m_duration;

    const bool nextPlaying = payload.value(QStringLiteral("playing")).toBool(false);
    const double nextRate = resolvePlaybackRate(payload);
    const double nextPos = computeCurrentPosition(payload, nowSec, hasElapsedSample, isDiff);
    const bool newTrack = nextTitle != m_title || nextArtist != m_artist || nextAlbum != m_album
        || nextSource != m_source;

    if (!m_applyingFollow) {
        m_publishing = true;
        emit playerChanged(nextTitle, nextArtist, nextAlbum, nextDur, nextPos, nextPlaying);
        m_publishing = false;
    }
    if (m_held && newTrack && !m_following) {
        m_heldPayload = payload;
        // The old song is still heard, so it still pauses and resumes.
        if (nextPlaying != m_playing) {
            m_position = m_anchorPosition = rawPosition();
            m_clock.restart();
            m_playing = nextPlaying;
            emit playingChanged();
            emit positionChanged();
        }
        return;
    }
    m_heldPayload = {};

    QString nextArtwork = m_artworkUrl;
    const QString artB64 = payload.value(QStringLiteral("artworkData")).toString();
    if (artB64.isEmpty()) {
        if (!m_lastArtworkBase64.isEmpty()) {
            m_lastArtworkBase64.clear();
            if (m_artworkProvider)
                m_artworkProvider->clear();
            nextArtwork.clear();
        }
    } else if (newTrack || artB64 != m_lastArtworkBase64) {
        m_lastArtworkBase64 = artB64;
        if (m_artworkProvider) {
            const QString url = m_artworkProvider->setArtworkBytes(QByteArray::fromBase64(artB64.toLatin1()));
            if (!url.isEmpty()) {
                nextArtwork = url;
            } else if (newTrack) {
                m_artworkProvider->clear();
                nextArtwork.clear();
            }
        }
    }

    const bool metaChanged = (newTrack || nextArtwork != m_artworkUrl
        || !qFuzzyCompare(nextDur + 1.0, m_duration + 1.0));
    const bool playChanged = (nextPlaying != m_playing);

    const bool newSong = nextTitle != m_title || nextArtist != m_artist;
    const QString shownArtwork = artwork();
    m_title = nextTitle;
    m_artist = nextArtist;
    m_album = nextAlbum;
    if (newSong)
        loadSavedArtwork();
    m_source = nextSource;
    m_songLink = payload.value(QStringLiteral("songLink")).toString();
    m_artworkUrl = nextArtwork;
    m_artworkHold.update(shownArtwork, songArtwork(), newSong);
    m_duration = nextDur;
    m_playing = nextPlaying;
    m_playbackRate = nextRate;
    m_position = nextPos;
    m_anchorPosition = nextPos;
    m_clock.restart();

    if (metaChanged)
        emit trackChanged();
    if (playChanged)
        emit playingChanged();
    emit positionChanged();

    requestLyricsIfNeeded(nextTitle, nextArtist, nextAlbum, nextDur);
}

QVariantList MediaRemoteBackend::lyricsSources() const
{
    return LyricsProvider::sourceList();
}

QVariantMap MediaRemoteBackend::lyricsChoice() const
{
    return LyricsProvider::trackOverride(m_title, m_artist);
}

void MediaRemoteBackend::chooseLyrics(const QString &sourceId, const QString &searchTitle,
                                     const QString &searchArtist)
{
    if (m_title.trimmed().isEmpty())
        return;
    LyricsProvider::setTrackOverride(m_title, m_artist, sourceId,
                                     searchTitle.trimmed(), searchArtist.trimmed());
    // Forget the current request so the same track is looked up again.
    m_lyricsTrackIdentity.clear();
    m_lyricsLocal = false;
    requestLyricsIfNeeded(m_title, m_artist, m_album, m_duration);
}

void MediaRemoteBackend::requestLyricsIfNeeded(const QString &title,
                                               const QString &artist,
                                               const QString &album,
                                               double duration)
{
    const QString cleanTitle = title.trimmed();
    const QString cleanArtist = artist.trimmed();
    const QString cleanAlbum = album.trimmed();
    const QString identity = cleanTitle + QLatin1Char('\x1f')
        + cleanArtist + QLatin1Char('\x1f') + cleanAlbum;

    const bool sameTrack = (identity == m_lyricsTrackIdentity);
    const qint64 prevDurSec = static_cast<qint64>(std::llround(std::max(0.0, m_lyricsTrackDuration)));
    const qint64 nextDurSec = static_cast<qint64>(std::llround(std::max(0.0, duration)));
    const bool significantDurationChange =
        (prevDurSec <= 0 && nextDurSec > 0)
        || (prevDurSec > 0 && nextDurSec > 0 && std::abs(nextDurSec - prevDurSec) > 2);

    if (sameTrack && !significantDurationChange)
        return;

    m_lyricsTrackIdentity = identity;
    m_lyricsTrackDuration = duration;

    if (!sameTrack) {
        const bool hadLyrics = !m_lyrics.isEmpty() || !m_lyricsSource.isEmpty() || !m_lyricsLoading;
        m_lyrics.clear();
        clearLyricsMetadata();
        m_lyricsLoading = !cleanTitle.isEmpty();
        if (hadLyrics)
            emit lyricsChanged();
    } else if (!m_lyricsLocal && !m_lyricsLoading) {
        m_lyricsLoading = !cleanTitle.isEmpty();
        emit lyricsChanged();
    }

    if (sameTrack && m_lyricsLocal)
        return;

    if (cleanTitle.isEmpty()) {
        m_lyricsProvider.cancel();
        m_lyricsRequestId = 0;
        return;
    }

    if (loadSavedLyrics(cleanTitle, cleanArtist))
        return;

    m_lyricsRequestId = m_lyricsProvider.fetch({cleanTitle, cleanArtist, cleanAlbum, duration});
}

void MediaRemoteBackend::clearLyricsMetadata()
{
    m_lyricsSource.clear();
    m_lyricsLocal = false;
    m_lyricsWriters.clear();
    m_lyricsSyncer.clear();
    m_lyricsSyncerUrl.clear();
    m_lyricsUploader.clear();
    m_lyricsUploaderUrl.clear();
    m_lyricsDiscordName.clear();
    m_lyricsDiscordUrl.clear();
}

void MediaRemoteBackend::onLyricsResolved(quint64 requestId,
                                          const QVariantList &lines,
                                          const QString &source,
                                          const QString &communityAuthor,
                                          const QString &communityAuthorUrl,
                                          const QVariantMap &credits)
{
    if (requestId != m_lyricsRequestId)
        return;

    m_lyrics = lines;
    m_lyricsSource = source;
    m_lyricsLocal = false;
    m_lyricsWriters = credits.value(QStringLiteral("writers")).toString();
    m_lyricsSyncer = credits.value(QStringLiteral("syncer")).toString();
    if (m_lyricsSyncer.isEmpty())
        m_lyricsSyncer = communityAuthor;
    m_lyricsSyncerUrl = credits.value(QStringLiteral("syncerUrl")).toString();
    if (m_lyricsSyncerUrl.isEmpty())
        m_lyricsSyncerUrl = communityAuthorUrl;
    m_lyricsUploader = credits.value(QStringLiteral("uploader")).toString();
    m_lyricsUploaderUrl = credits.value(QStringLiteral("uploaderUrl")).toString();

    if (source == QLatin1String("LyricsFlow") || source == QLatin1String("LyricsFlow Community")) {
        m_lyricsDiscordName = QStringLiteral("LyricsFlow");
        m_lyricsDiscordUrl = QStringLiteral("https://discord.gg/zXb7sTJrrq");
    } else if (source == QLatin1String("Unison (Better Lyrics)") || source == QLatin1String("Better Lyrics QQ")) {
        m_lyricsDiscordName = QStringLiteral("Better Lyrics");
        m_lyricsDiscordUrl = QStringLiteral("https://discord.gg/UsHE3d5fWF");
    } else {
        m_lyricsDiscordName.clear();
        m_lyricsDiscordUrl.clear();
    }

    m_lyricsLoading = false;
    emit lyricsChanged();
}

// The person's own file for this song, unless they switched to another source.
bool MediaRemoteBackend::loadSavedLyrics(const QString &title, const QString &artist)
{
    if (LyricsProvider::trackOverride(title, artist).value(QStringLiteral("source")).toString()
        != QLatin1String(SongFiles::lyricsSourceId))
        return false;
    QFile file(SongFiles::path(QStringLiteral("lyrics"), title, artist));
    if (file.fileName().isEmpty() || !file.open(QIODevice::ReadOnly))
        return false;
    const QString name = SongFiles::name(QStringLiteral("lyrics"), title, artist);
    LyricsParser::LyricsCredits credits;
    QVariantList lines = LyricsParser::parseLyrics(QString::fromUtf8(file.readAll()), name, &credits);
    if (lines.isEmpty())
        return false;
    LyricsParser::appendCreditLines(lines, credits);

    m_lyricsProvider.cancel();
    m_lyricsRequestId = 0;
    m_lyrics = lines;
    clearLyricsMetadata();
    m_lyricsLocal = true;
    m_lyricsSource = name;
    m_lyricsWriters = credits.writers.join(QStringLiteral(", "));
    m_lyricsLoading = false;
    emit lyricsChanged();
    return true;
}

void MediaRemoteBackend::loadSavedArtwork()
{
    if (m_artworkProvider)
        m_customArtworkUrl = m_artworkProvider->setCustomArtwork(
            SongFiles::path(QStringLiteral("artwork"), m_title, m_artist));
}

void MediaRemoteBackend::songFilesChanged(const QString &kind, const QString &title, const QString &artist)
{
    if (!SongFiles::sameSong(title, artist, m_title, m_artist))
        return;
    if (kind == QLatin1String("lyrics")) {
        m_lyricsTrackIdentity.clear();
        m_lyricsLocal = false;
        requestLyricsIfNeeded(m_title, m_artist, m_album, m_duration);
    } else if (kind == QLatin1String("artwork")) {
        loadSavedArtwork();
        m_artworkHold.update({}, songArtwork(), false);
        emit trackChanged();
    }
}

void MediaRemoteBackend::publishIdle()
{
    m_ownPayload = {};
    if (m_following)
        return;
    const QString shownArtwork = artwork();
    m_held = false;
    m_heldPayload = {};
    m_anchor = PlaybackAnchor{};
    m_lastArtworkBase64.clear();
    if (m_artworkProvider)
        m_artworkProvider->clear();

    m_lyricsProvider.cancel();
    m_lyricsTrackIdentity.clear();
    m_lyricsTrackDuration = 0.0;
    m_lyricsRequestId = 0;
    clearLyricsMetadata();
    m_lyricsLoading = false;

    m_title = QStringLiteral("No song playing");
    m_artist.clear();
    m_album.clear();
    m_source.clear();
    m_artworkUrl.clear();
    m_customArtworkUrl.clear();
    if (m_artworkProvider)
        m_artworkProvider->setCustomArtwork({});
    m_artworkHold.update(shownArtwork, {}, false);
    m_lyrics.clear();
    m_duration = 0.0;
    m_position = 0.0;
    m_anchorPosition = 0.0;
    m_playbackRate = 0.0;
    const bool wasPlaying = m_playing;
    m_playing = false;
    m_clock.restart();

    emit trackChanged();
    emit lyricsChanged();
    if (wasPlaying)
        emit playingChanged();
    emit positionChanged();
}

double MediaRemoteBackend::rawPosition() const
{
    if (!m_playing || m_playbackRate <= 0.0)
        return m_anchorPosition;
    const double elapsed = static_cast<double>(m_clock.nsecsElapsed()) / 1e9;
    const double p = m_anchorPosition + elapsed * m_playbackRate;
    // A held song plays on here after the player has left it.
    return m_duration > 0.0 && !m_held ? std::min(m_duration, p) : p;
}

double MediaRemoteBackend::heardAt(double position) const
{
    const double heard = std::max(0.0, position - (m_following ? 0.0 : m_shownDelay));
    return m_duration > 0.0 ? std::min(m_duration, heard) : heard;
}

void MediaRemoteBackend::setShownDelay(double seconds)
{
    if (qFuzzyCompare(m_shownDelay + 1.0, seconds + 1.0))
        return;
    m_shownDelay = seconds;
    emit positionChanged();
}

void MediaRemoteBackend::setHeld(bool held)
{
    if (m_held == held)
        return;
    m_held = held;
    if (held)
        return;
    const QJsonObject next = std::exchange(m_heldPayload, {});
    // Let go from within an update, that update is the newer one.
    if (!next.isEmpty() && !m_publishing)
        publishPayload(next, true, false);
}

// For changes made here, which the player confirms only later.
void MediaRemoteBackend::reportPlayer()
{
    if (!m_following)
        emit playerChanged(m_title, m_artist, m_album, m_duration, rawPosition(), m_playing);
}

void MediaRemoteBackend::togglePlay()
{
    if (m_playing)
        pause();
    else
        play();
}

void MediaRemoteBackend::play()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("play"), 0);
        return;
    }
    if (!m_controlsAvailable)
        return;
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->command(QStringLiteral("play"));
    return;
#endif
    // Optimistic UI update on the same frame; MediaRemote stream confirms shortly after.
    if (!m_playing) {
        m_awaitingPauseConfirm = false;
        m_position = rawPosition();
        m_anchorPosition = m_position;
        m_playing = true;
        m_playbackRate = m_playbackRate > 0.0 ? m_playbackRate : 1.0;
        m_clock.restart();
        emit playingChanged();
        reportPlayer();
    }
    sendCommand(QStringLiteral("0"));
}

void MediaRemoteBackend::pause()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("pause"), 0);
        return;
    }
    if (!m_controlsAvailable)
        return;
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->command(QStringLiteral("pause"));
    return;
#endif
    if (m_playing) {
        m_position = rawPosition();
        m_anchorPosition = m_position;
        m_playing = false;
        m_playbackRate = 0.0;
        m_awaitingPauseConfirm = true;
        m_clock.restart();
        emit positionChanged();
        emit playingChanged();
        reportPlayer();
    }
    sendCommand(QStringLiteral("1"));
}

void MediaRemoteBackend::next()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("next"), 0);
        return;
    }
    if (!m_controlsAvailable)
        return;
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->command(QStringLiteral("next"));
#else
    sendCommand(QStringLiteral("4"));
#endif
}

void MediaRemoteBackend::previous()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("previous"), 0);
        return;
    }
    if (!m_controlsAvailable)
        return;
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    m_desktopMedia->command(QStringLiteral("previous"));
#else
    sendCommand(QStringLiteral("5"));
#endif
}

void MediaRemoteBackend::sendCommand(const QString &mrCommand)
{
    if (m_stopping || m_scriptPath.isEmpty() || m_frameworkPath.isEmpty())
        return;
    if (m_onChosenSource) {
        m_mediaSources->send(m_chosenSource, mrCommand);
        return;
    }
    auto *child = new QProcess(this);
    child->setProgram(kPerlPath);
    child->setArguments({
        m_scriptPath,
        m_frameworkPath,
        QStringLiteral("send"),
        mrCommand,
    });
    connect(child, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            child, &QObject::deleteLater);
    child->start(QIODevice::ReadOnly);
}

void MediaRemoteBackend::seek(double seconds)
{
    if (!std::isfinite(seconds) || m_stopping)
        return;
    if (m_following) {
        emit remoteCommand(QStringLiteral("seek"), std::max(0.0, seconds));
        return;
    }
    setHeld(false); // seeking is in the song the player is on
    const double clamped = m_duration > 0.0 ? std::clamp(seconds, 0.0, m_duration) : std::max(0.0, seconds);
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    if (m_controlsAvailable)
        m_desktopMedia->seek(clamped);
    return;
#endif
    m_position = clamped;
    m_anchorPosition = clamped;
    m_clock.restart();
    if (m_anchor.valid) {
        m_anchor.position = clamped;
        m_anchor.at = static_cast<double>(QDateTime::currentMSecsSinceEpoch()) / 1000.0;
    }
    emit positionChanged();
    reportPlayer();

    m_pendingSeekMicros = static_cast<qint64>(std::llround(clamped * 1000000.0));
    m_hasPendingSeek = true;
    pumpSeek();
}

void MediaRemoteBackend::pumpSeek()
{
    if (m_seekProcess || !m_hasPendingSeek || m_stopping || m_scriptPath.isEmpty())
        return;
    const qint64 micros = m_pendingSeekMicros;
    m_hasPendingSeek = false;
    if (m_onChosenSource) {
        m_mediaSources->seek(m_chosenSource, micros);
        return;
    }

    auto *child = new QProcess(this);
    m_seekProcess = child;
    child->setProgram(kPerlPath);
    child->setArguments({
        m_scriptPath,
        m_frameworkPath,
        QStringLiteral("seek"),
        QString::number(micros),
    });
    connect(child, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, child](int, QProcess::ExitStatus) {
        if (m_seekProcess == child)
            m_seekProcess = nullptr;
        child->deleteLater();
        pumpSeek();
    });
    child->start(QIODevice::ReadOnly);
}

void MediaRemoteBackend::setVolume(double fraction)
{
    const double clamped = std::clamp(fraction, 0.0, 1.0);
    if (qFuzzyCompare(m_volume + 1.0, clamped + 1.0))
        return;
    m_volume = clamped;
    m_systemVolume->set(clamped);
    emit volumeChanged();
}

bool MediaRemoteBackend::volumeAvailable() const
{
    return m_systemVolume->available();
}

QString MediaRemoteBackend::formatTime(double seconds) const
{
    const int whole = std::max(0, static_cast<int>(seconds));
    return QStringLiteral("%1:%2").arg(whole / 60).arg(whole % 60, 2, 10, QLatin1Char('0'));
}

void MediaRemoteBackend::tick()
{
    if (!m_playing || m_playbackRate <= 0.0)
        return;
    m_position = rawPosition();
    emit positionChanged();
}
