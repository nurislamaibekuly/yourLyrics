#include "androidmediabackend.h"
#include "artworkprovider.h"
#include "songfiles.h"
#include "lyrics/lyricsparser.h"

#include <QCoreApplication>
#include <QDebug>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QThread>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

#include <algorithm>
#include <cmath>
#include <utility>

namespace {
#ifdef Q_OS_ANDROID
constexpr const char *kBridgeClass = "com/nurislamaibekuly/yourlyrics/MediaSessionBridge";
#endif
} // namespace

AndroidMediaBackend::AndroidMediaBackend(ArtworkImageProvider *artworkProvider, QObject *parent)
    : QObject(parent)
    , m_artworkProvider(artworkProvider)
    , m_lyricsProvider(this)
    , m_net(this)
{
    m_clock.start();

    connect(&m_lyricsProvider, &LyricsProvider::lyricsResolved,
            this, &AndroidMediaBackend::onLyricsResolved);

    m_tickTimer.setInterval(100);
    m_tickTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_tickTimer, &QTimer::timeout, this, &AndroidMediaBackend::tick);
}

double AndroidMediaBackend::artworkLean() const
{
    return m_artworkProvider ? m_artworkProvider->lean(artwork()) : 0;
}

AndroidMediaBackend::~AndroidMediaBackend()
{
    stop();
}

void AndroidMediaBackend::start()
{
#ifdef Q_OS_ANDROID
    QJniObject ctx = QNativeInterface::QAndroidApplication::context();
    if (ctx.isValid()) {
        QJniObject::callStaticMethod<void>(
            kBridgeClass,
            "init",
            "(Landroid/content/Context;)V",
            ctx.object());
    }
    syncSystemVolume();
#endif
    m_tickTimer.start();
    pollBridge();
}

void AndroidMediaBackend::stop()
{
    m_tickTimer.stop();
    m_lyricsProvider.cancel();
    if (m_artworkReply) {
        m_artworkReply->abort();
        m_artworkReply->deleteLater();
        m_artworkReply = nullptr;
    }
}

void AndroidMediaBackend::setBackgrounded(bool backgrounded)
{
    if (backgrounded) {
        m_tickTimer.stop();
        if (m_artworkReply) {
            m_artworkReply->abort();
            m_artworkReply->deleteLater();
            m_artworkReply = nullptr;
        }
    } else {
        if (!m_tickTimer.isActive())
            m_tickTimer.start();
        refresh();
    }
}

void AndroidMediaBackend::reloadProviderLyrics()
{
    if (m_lyricsLocal || m_lyricsTrackIdentity.isEmpty())
        return;
    m_lyricsTrackIdentity.clear();
    requestLyricsIfNeeded(m_title, m_artist, m_album, m_duration);
}

void AndroidMediaBackend::refresh()
{
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kBridgeClass, "refreshSessions", "()V");
    syncSystemVolume();
#endif
    pollBridge();
}

void AndroidMediaBackend::pollBridge()
{
#ifdef Q_OS_ANDROID
    const jlong rev = QJniObject::callStaticMethod<jlong>(kBridgeClass, "getRevision", "()J");
    if (rev == m_lastRevision)
        return;
    m_lastRevision = rev;

    const QJniObject jsonObj = QJniObject::callStaticObjectMethod(
        kBridgeClass, "getStateJson", "()Ljava/lang/String;");
    if (!jsonObj.isValid())
        return;
    applyStateJson(jsonObj.toString());
#endif
}

void AndroidMediaBackend::follow(const QVariantMap &song)
{
    if (!m_following) {
        m_following = true;
        m_ownState.clear();
        m_lastRevision = -1; // reads this device's own state once more, to keep it
        m_followCover.clear();
        emit controlsChanged();
    }
    const bool controls = m_controlsAvailable;
    const bool permission = m_hasPermission;
    m_applyingFollow = true;
    applyStateJson(QString::fromUtf8(QJsonDocument(QJsonObject{
        {QStringLiteral("hasMedia"), true},
        {QStringLiteral("title"), song.value(QStringLiteral("title")).toString()},
        {QStringLiteral("artist"), song.value(QStringLiteral("artist")).toString()},
        {QStringLiteral("album"), song.value(QStringLiteral("album")).toString()},
        {QStringLiteral("durationMs"), song.value(QStringLiteral("duration")).toDouble() * 1000.0},
        {QStringLiteral("positionMs"), song.value(QStringLiteral("position")).toDouble() * 1000.0},
        {QStringLiteral("playing"), song.value(QStringLiteral("playing")).toBool()},
        {QStringLiteral("controlsAvailable"), controls},
    }).toJson(QJsonDocument::Compact)));
    m_applyingFollow = false;
    m_hasPermission = permission;

    // The cover comes a moment after the song.
    const QByteArray cover = song.value(QStringLiteral("cover")).toByteArray();
    if (cover.isEmpty() || !m_artworkProvider || (cover == m_followCover && !m_artworkUrl.isEmpty()))
        return;
    m_followCover = cover;
    const QString url = m_artworkProvider->setArtworkBytes(cover);
    if (url.isEmpty() || url == m_artworkUrl)
        return;
    const QString shown = artwork();
    m_artworkUrl = url;
    m_artworkHold.update(shown, songArtwork(), false);
    emit trackChanged();
}

void AndroidMediaBackend::unfollow()
{
    if (!m_following)
        return;
    m_following = false;
    m_lastArtworkRevision = -1;
    m_lastArtworkUri.clear();
    emit controlsChanged();
    const QString own = std::exchange(m_ownState, {});
    if (own.isEmpty())
        publishIdle(m_hasPermission);
    else
        applyStateJson(own);
}

void AndroidMediaBackend::applyStateJson(const QString &json)
{
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(json.toUtf8(), &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return;

    const QJsonObject obj = doc.object();
    const bool hasPermission = obj.value(QStringLiteral("hasPermission")).toBool(true);
    const bool hasMedia = obj.value(QStringLiteral("hasMedia")).toBool(false);
    if (m_following && !m_applyingFollow) {
        m_hasPermission = hasPermission;
        if (!hasPermission || !hasMedia || !obj.value(QStringLiteral("playing")).toBool(false)) {
            m_ownState = json;
            return;
        }
        // Something plays here now: this device takes over.
        m_following = false;
        m_ownState.clear();
        m_lastArtworkRevision = -1;
        m_lastArtworkUri.clear();
        emit controlsChanged();
    }
    m_hasPermission = hasPermission;

    if (!hasPermission || !hasMedia) {
        publishIdle(hasPermission);
        return;
    }

    const QString nextTitle = obj.value(QStringLiteral("title")).toString();
    const QString nextArtist = obj.value(QStringLiteral("artist")).toString();
    const QString nextAlbum = obj.value(QStringLiteral("album")).toString();
    const QString nextSource = obj.value(QStringLiteral("source")).toString();
    const double nextDur = std::max(0.0, obj.value(QStringLiteral("durationMs")).toDouble(0.0) / 1000.0);
    const double nextPos = std::max(0.0, obj.value(QStringLiteral("positionMs")).toDouble(0.0) / 1000.0);
    const bool nextPlaying = obj.value(QStringLiteral("playing")).toBool(false);
    const double nextRate = nextPlaying
        ? std::max(0.1, obj.value(QStringLiteral("speed")).toDouble(1.0))
        : 0.0;
    const bool nextControls = obj.value(QStringLiteral("controlsAvailable")).toBool(true);

    QString nextArtwork = m_artworkUrl;
    const bool hasArtworkBytes = obj.value(QStringLiteral("hasArtworkBytes")).toBool(false);
    const qint64 artRev = static_cast<qint64>(obj.value(QStringLiteral("artworkRevision")).toDouble(0.0));
    const QString artworkUri = obj.value(QStringLiteral("artworkUri")).toString();

    if (hasArtworkBytes) {
        if (artRev != m_lastArtworkRevision) {
            m_lastArtworkRevision = artRev;
            m_lastArtworkUri.clear();
#ifdef Q_OS_ANDROID
            QJniObject arrObj = QJniObject::callStaticObjectMethod(
                kBridgeClass, "getArtworkBytes", "()[B");
            if (arrObj.isValid() && m_artworkProvider) {
                QJniEnvironment env;
                auto jbytes = arrObj.object<jbyteArray>();
                const jsize len = env->GetArrayLength(jbytes);
                if (len > 0) {
                    QByteArray bytes(len, Qt::Uninitialized);
                    env->GetByteArrayRegion(jbytes, 0, len, reinterpret_cast<jbyte *>(bytes.data()));
                    const QString url = m_artworkProvider->setArtworkBytes(bytes);
                    if (!url.isEmpty())
                        nextArtwork = url;
                }
            }
#endif
        }
    } else if (!artworkUri.isEmpty() && (artworkUri.startsWith(QStringLiteral("http://"))
                                         || artworkUri.startsWith(QStringLiteral("https://")))) {
        if (artworkUri != m_lastArtworkUri) {
            m_lastArtworkUri = artworkUri;
            // Shown until this one arrives, but not for good if it never does.
            nextArtwork.clear();
            fetchArtworkUri(artworkUri);
        }
    } else if (nextTitle != m_title || nextArtist != m_artist) {
        m_lastArtworkUri.clear();
        if (m_artworkProvider)
            m_artworkProvider->clear();
        nextArtwork.clear();
    }

    const bool metaChanged = (nextTitle != m_title || nextArtist != m_artist || nextAlbum != m_album
        || nextSource != m_source || nextArtwork != m_artworkUrl
        || !qFuzzyCompare(nextDur + 1.0, m_duration + 1.0));
    const bool playChanged = (nextPlaying != m_playing);
    const bool ctrlChanged = (nextControls != m_controlsAvailable);

    const bool newSong = nextTitle != m_title || nextArtist != m_artist;
    const QString shownArtwork = artwork();
    m_title = nextTitle;
    m_artist = nextArtist;
    m_album = nextAlbum;
    if (newSong)
        loadSavedArtwork();
    m_source = nextSource;
    m_songLink = obj.value(QStringLiteral("songLink")).toString();
    m_artworkUrl = nextArtwork;
    m_artworkHold.update(shownArtwork, songArtwork(), newSong);
    m_duration = nextDur;
    m_playing = nextPlaying;
    m_playbackRate = nextRate;
    m_controlsAvailable = nextControls;
    m_position = (m_duration > 0.0) ? std::min(nextPos, m_duration) : nextPos;
    m_anchorPosition = m_position;
    m_clock.restart();

    if (metaChanged)
        emit trackChanged();
    if (playChanged)
        emit playingChanged();
    if (ctrlChanged)
        emit controlsChanged();
    emit positionChanged();

    requestLyricsIfNeeded(nextTitle, nextArtist, nextAlbum, nextDur);
}

void AndroidMediaBackend::fetchArtworkUri(const QString &uri)
{
#ifdef Q_OS_ANDROID
    QPointer<AndroidMediaBackend> self(this);
    QThread *worker = QThread::create([self, uri]() {
        const QJniObject jUrl = QJniObject::fromString(uri);
        const QJniObject jUa = QJniObject::fromString(QStringLiteral("yourLyrics"));
        const QJniObject jAccept = QJniObject::fromString(QStringLiteral("image/*,*/*;q=0.8"));
        const QJniObject arrObj = QJniObject::callStaticObjectMethod(
            "com/nurislamaibekuly/yourlyrics/HttpBridge",
            "get",
            "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;II)[B",
            jUrl.object<jstring>(),
            jUa.object<jstring>(),
            jAccept.object<jstring>(),
            static_cast<jint>(8000),
            static_cast<jint>(8 * 1024 * 1024));
        if (!self || !arrObj.isValid())
            return;
        QJniEnvironment env;
        auto jbytes = arrObj.object<jbyteArray>();
        const jsize len = env->GetArrayLength(jbytes);
        if (len <= 4)
            return;
        QByteArray raw(len, Qt::Uninitialized);
        env->GetByteArrayRegion(jbytes, 0, len, reinterpret_cast<jbyte *>(raw.data()));
        const auto *u = reinterpret_cast<const unsigned char *>(raw.constData());
        const int status = (int(u[0]) << 24) | (int(u[1]) << 16) | (int(u[2]) << 8) | int(u[3]);
        if (status < 200 || status >= 300)
            return;
        const QByteArray imgBytes = raw.mid(4);
        QMetaObject::invokeMethod(self.data(), [self, uri, imgBytes]() {
            if (!self || uri != self->m_lastArtworkUri || !self->m_artworkProvider)
                return;
            const QString url = self->m_artworkProvider->setArtworkBytes(imgBytes);
            if (!url.isEmpty() && url != self->m_artworkUrl) {
                self->m_artworkUrl = url;
                self->m_artworkHold.update({}, url, false);
                emit self->trackChanged();
            }
        }, Qt::QueuedConnection);
    });
    connect(worker, &QThread::finished, worker, &QObject::deleteLater);
    worker->start();
#else
    Q_UNUSED(uri);
#endif
}

void AndroidMediaBackend::publishIdle(bool hasPermission)
{
    const QString shownArtwork = artwork();
    m_lastArtworkRevision = -1;
    m_lastArtworkUri.clear();
    if (m_artworkProvider)
        m_artworkProvider->clear();

    m_lyricsProvider.cancel();
    m_lyricsTrackIdentity.clear();
    m_lyricsTrackDuration = 0.0;
    m_lyricsRequestId = 0;
    clearLyricsMetadata();
    m_lyricsLoading = false;

    const QString nextTitle = hasPermission
        ? QStringLiteral("No song playing")
        : QStringLiteral("Enable Notification Access");
    const QString nextArtist = hasPermission
        ? QString()
        : QStringLiteral("Tap Play to allow yourLyrics in Settings");
    const bool nextControls = !hasPermission;

    const bool metaChanged = (nextTitle != m_title || nextArtist != m_artist
        || !m_album.isEmpty() || !m_source.isEmpty() || !m_artworkUrl.isEmpty() || m_duration > 0.0);
    const bool wasPlaying = m_playing;
    const bool ctrlChanged = (nextControls != m_controlsAvailable);

    m_title = nextTitle;
    m_artist = nextArtist;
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
    m_playing = false;
    m_controlsAvailable = nextControls;
    m_clock.restart();

    if (metaChanged)
        emit trackChanged();
    emit lyricsChanged();
    if (wasPlaying)
        emit playingChanged();
    if (ctrlChanged)
        emit controlsChanged();
    emit positionChanged();
}

QVariantList AndroidMediaBackend::lyricsSources() const
{
    return LyricsProvider::sourceList();
}

QVariantMap AndroidMediaBackend::lyricsChoice() const
{
    return LyricsProvider::trackOverride(m_title, m_artist);
}

void AndroidMediaBackend::chooseLyrics(const QString &sourceId, const QString &searchTitle,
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

void AndroidMediaBackend::requestLyricsIfNeeded(const QString &title,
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

void AndroidMediaBackend::clearLyricsMetadata()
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

void AndroidMediaBackend::onLyricsResolved(quint64 requestId,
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
bool AndroidMediaBackend::loadSavedLyrics(const QString &title, const QString &artist)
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

void AndroidMediaBackend::loadSavedArtwork()
{
    if (m_artworkProvider)
        m_customArtworkUrl = m_artworkProvider->setCustomArtwork(
            SongFiles::path(QStringLiteral("artwork"), m_title, m_artist));
}

void AndroidMediaBackend::songFilesChanged(const QString &kind, const QString &title, const QString &artist)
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

double AndroidMediaBackend::livePosition() const
{
    if (!m_playing || m_playbackRate <= 0.0)
        return m_anchorPosition;
    const double elapsed = static_cast<double>(m_clock.nsecsElapsed()) / 1e9;
    const double p = m_anchorPosition + elapsed * m_playbackRate;
    return m_duration > 0.0 ? std::min(m_duration, p) : p;
}

void AndroidMediaBackend::togglePlay()
{
    if (m_following) {
        emit remoteCommand(m_playing ? QStringLiteral("pause") : QStringLiteral("play"), 0);
        return;
    }
    if (!m_hasPermission) {
#ifdef Q_OS_ANDROID
        QJniObject ctx = QNativeInterface::QAndroidApplication::context();
        QJniObject::callStaticMethod<void>(
            kBridgeClass,
            "openNotificationAccessSettings",
            "(Landroid/content/Context;)V",
            ctx.object());
#endif
        return;
    }
    if (m_playing)
        pause();
    else
        play();
}

void AndroidMediaBackend::play()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("play"), 0);
        return;
    }
    if (!m_hasPermission) {
        togglePlay();
        return;
    }
    if (!m_controlsAvailable)
        return;
    if (!m_playing) {
        m_position = livePosition();
        m_anchorPosition = m_position;
        m_playing = true;
        m_playbackRate = m_playbackRate > 0.0 ? m_playbackRate : 1.0;
        m_clock.restart();
        emit playingChanged();
    }
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kBridgeClass, "play", "()V");
#endif
}

void AndroidMediaBackend::pause()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("pause"), 0);
        return;
    }
    if (!m_controlsAvailable || !m_hasPermission)
        return;
    if (m_playing) {
        m_position = livePosition();
        m_anchorPosition = m_position;
        m_playing = false;
        m_playbackRate = 0.0;
        m_clock.restart();
        emit positionChanged();
        emit playingChanged();
    }
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kBridgeClass, "pause", "()V");
#endif
}

void AndroidMediaBackend::next()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("next"), 0);
        return;
    }
    if (!m_controlsAvailable || !m_hasPermission)
        return;
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kBridgeClass, "next", "()V");
#endif
}

void AndroidMediaBackend::previous()
{
    if (m_following) {
        emit remoteCommand(QStringLiteral("previous"), 0);
        return;
    }
    if (!m_controlsAvailable || !m_hasPermission)
        return;
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kBridgeClass, "previous", "()V");
#endif
}

void AndroidMediaBackend::seek(double seconds)
{
    if (!std::isfinite(seconds))
        return;
    if (m_following) {
        emit remoteCommand(QStringLiteral("seek"), std::max(0.0, seconds));
        return;
    }
    if (!m_hasPermission)
        return;
    const double clamped = m_duration > 0.0 ? std::clamp(seconds, 0.0, m_duration) : std::max(0.0, seconds);
    m_position = clamped;
    m_anchorPosition = clamped;
    m_clock.restart();
    emit positionChanged();
#ifdef Q_OS_ANDROID
    const jlong posMs = static_cast<jlong>(std::llround(clamped * 1000.0));
    QJniObject::callStaticMethod<void>(kBridgeClass, "seekTo", "(J)V", posMs);
#endif
}

void AndroidMediaBackend::setVolume(double fraction)
{
    const double clamped = std::clamp(fraction, 0.0, 1.0);
    m_sinceVolumeSet.start();
    if (!qFuzzyCompare(m_volume + 1.0, clamped + 1.0)) {
        m_volume = clamped;
        emit volumeChanged();
    }
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kBridgeClass, "setVolume", "(D)V", static_cast<jdouble>(clamped));
#endif
}

void AndroidMediaBackend::syncSystemVolume()
{
#ifdef Q_OS_ANDROID
    // Phones have as few as 15 steps. Their rounded answer would pull the slider back from
    // under a finger that is still moving it.
    if (m_sinceVolumeSet.isValid() && m_sinceVolumeSet.elapsed() < 1000)
        return;
    const jdouble sysVol = QJniObject::callStaticMethod<jdouble>(kBridgeClass, "getVolume", "()D");
    // Below 0: the volume of this device is fixed.
    const bool available = sysVol >= 0.0;
    const double clamped = available ? std::clamp(static_cast<double>(sysVol), 0.0, 1.0) : m_volume;
    if (available != m_volumeAvailable || std::abs(clamped - m_volume) > 0.015) {
        m_volumeAvailable = available;
        m_volume = clamped;
        emit volumeChanged();
    }
#endif
}

QString AndroidMediaBackend::formatTime(double seconds) const
{
    const int whole = std::max(0, static_cast<int>(seconds));
    return QStringLiteral("%1:%2").arg(whole / 60).arg(whole % 60, 2, 10, QLatin1Char('0'));
}

void AndroidMediaBackend::tick()
{
    pollBridge();

    if (++m_volumePollCounter >= 5) {
        m_volumePollCounter = 0;
        syncSystemVolume();
    }

    if (!m_playing || m_playbackRate <= 0.0)
        return;
    m_position = livePosition();
    emit positionChanged();
}
