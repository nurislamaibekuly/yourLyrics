#pragma once

#include "lyrics/lyricsprovider.h"

#include <QElapsedTimer>
#include <QJsonObject>
#include <QObject>
#include <QProcess>
#include <QString>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

#if defined(Q_OS_WIN)
#include <memory>
class WindowsMediaSession;
using DesktopMediaSession = WindowsMediaSession;
#elif defined(Q_OS_LINUX)
#include <memory>
class LinuxMediaSession;
using DesktopMediaSession = LinuxMediaSession;
#endif

class ArtworkImageProvider;

// Desktop player state and lyrics shared by the platform media adapters.
class MediaRemoteBackend final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString title READ title NOTIFY trackChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY trackChanged)
    Q_PROPERTY(QString album READ album NOTIFY trackChanged)
    Q_PROPERTY(QString source READ source NOTIFY trackChanged)
    Q_PROPERTY(QString artwork READ artwork NOTIFY trackChanged)
    Q_PROPERTY(QVariantList lyrics READ lyrics NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsSource READ lyricsSource NOTIFY lyricsChanged)
    Q_PROPERTY(bool lyricsLocal READ lyricsLocal NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsWriters READ lyricsWriters NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsSyncer READ lyricsSyncer NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsSyncerUrl READ lyricsSyncerUrl NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsUploader READ lyricsUploader NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsUploaderUrl READ lyricsUploaderUrl NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsDiscordName READ lyricsDiscordName NOTIFY lyricsChanged)
    Q_PROPERTY(QString lyricsDiscordUrl READ lyricsDiscordUrl NOTIFY lyricsChanged)
    Q_PROPERTY(bool lyricsLoading READ lyricsLoading NOTIFY lyricsChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY trackChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(bool controlsAvailable READ controlsAvailable NOTIFY controlsChanged)
    Q_PROPERTY(double volume READ volume NOTIFY volumeChanged)

public:
    explicit MediaRemoteBackend(ArtworkImageProvider *artworkProvider, QObject *parent = nullptr);
    ~MediaRemoteBackend() override;

    static bool isAdapterAvailable(QString *scriptOut = nullptr, QString *frameworkOut = nullptr);

    void start();
    void reloadProviderLyrics();
    void stop();

    QString title() const { return m_title; }
    QString artist() const { return m_artist; }
    QString album() const { return m_album; }
    QString source() const { return m_source; }
    QString artwork() const { return m_artworkUrl; }
    QVariantList lyrics() const { return m_lyrics; }
    QString lyricsSource() const { return m_lyricsSource; }
    bool lyricsLocal() const { return m_lyricsLocal; }
    QString lyricsWriters() const { return m_lyricsWriters; }
    QString lyricsSyncer() const { return m_lyricsSyncer; }
    QString lyricsSyncerUrl() const { return m_lyricsSyncerUrl; }
    QString lyricsUploader() const { return m_lyricsUploader; }
    QString lyricsUploaderUrl() const { return m_lyricsUploaderUrl; }
    QString lyricsDiscordName() const { return m_lyricsDiscordName; }
    QString lyricsDiscordUrl() const { return m_lyricsDiscordUrl; }
    bool lyricsLoading() const { return m_lyricsLoading; }
    double position() const { return m_position; }
    double duration() const { return m_duration; }
    bool playing() const { return m_playing; }
    bool controlsAvailable() const { return m_controlsAvailable; }
    double volume() const { return m_volume; }

    Q_INVOKABLE double livePosition() const;
    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE void refresh();
    Q_INVOKABLE bool loadLocalLyricsFile(const QUrl &fileUrl);
    Q_INVOKABLE QVariantList lyricsSources() const;
    Q_INVOKABLE QVariantMap lyricsChoice() const;
    // Remembers a source and/or search terms for this song, then reloads.
    Q_INVOKABLE void chooseLyrics(const QString &sourceId, const QString &searchTitle,
                                  const QString &searchArtist);
    Q_INVOKABLE void setVolume(double fraction);
    Q_INVOKABLE QString formatTime(double seconds) const;

signals:
    void trackChanged();
    void lyricsChanged();
    void positionChanged();
    void playingChanged();
    void controlsChanged();
    void volumeChanged();

private:
    struct PlaybackAnchor {
        bool valid = false;
        QString trackKey;
        double elapsed = 0.0;
        bool hasTimestamp = false;
        double timestamp = 0.0;
        double position = 0.0;
        double at = 0.0;
        double rate = 0.0;
    };

    void seedFromGet();
    void handleStdout();
    void handleLine(const QByteArray &line);
    void handleStreamEvent(const QJsonObject &event);
    QJsonObject mergePayload(const QJsonObject &payload) const;
    void publishPayload(const QJsonObject &payload, bool hasElapsedSample, bool isDiff);
    void publishIdle();
    double computeCurrentPosition(const QJsonObject &payload, double nowSec, bool hasElapsedSample, bool isDiff);
    void requestLyricsIfNeeded(const QString &title,
                               const QString &artist,
                               const QString &album,
                               double duration);
    void onLyricsResolved(quint64 requestId,
                          const QVariantList &lines,
                          const QString &source,
                          const QString &communityAuthor,
                          const QString &communityAuthorUrl,
                          const QVariantMap &credits);
    void clearLyricsMetadata();
    void sendCommand(const QString &mrCommand);
    void pumpSeek();
    void tick();

    ArtworkImageProvider *m_artworkProvider = nullptr;
    LyricsProvider m_lyricsProvider;
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    std::unique_ptr<DesktopMediaSession> m_desktopMedia;
#endif
    QString m_scriptPath;
    QString m_frameworkPath;

    QProcess *m_streamProcess = nullptr;
    QProcess *m_seedProcess = nullptr;
    QProcess *m_seekProcess = nullptr;
    QByteArray m_stdoutBuffer;
    bool m_stopping = false;
    bool m_hasSeenMedia = false;
    quint64 m_streamEventRevision = 0;
    bool m_hasPendingSeek = false;
    qint64 m_pendingSeekMicros = 0;

    QJsonObject m_remoteState;
    PlaybackAnchor m_anchor;
    QString m_lastArtworkBase64;

    QString m_lyricsTrackIdentity;
    double m_lyricsTrackDuration = 0.0;
    quint64 m_lyricsRequestId = 0;
    QString m_lyricsSource;
    bool m_lyricsLocal = false;
    QString m_lyricsWriters;
    QString m_lyricsSyncer;
    QString m_lyricsSyncerUrl;
    QString m_lyricsUploader;
    QString m_lyricsUploaderUrl;
    QString m_lyricsDiscordName;
    QString m_lyricsDiscordUrl;
    bool m_lyricsLoading = false;

    QString m_title = QStringLiteral("No song playing");
    QString m_artist;
    QString m_album;
    QString m_source;
    QString m_artworkUrl;
    QVariantList m_lyrics;
    double m_position = 0.0;
    double m_anchorPosition = 0.0;
    double m_duration = 0.0;
    double m_playbackRate = 0.0;
    bool m_playing = false;
    bool m_controlsAvailable = false;
    double m_volume = 0.85;

    QElapsedTimer m_clock;
    QTimer m_tickTimer;
};
