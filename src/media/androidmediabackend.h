#pragma once

#include "artworkhold.h"
#include "lyrics/lyricsprovider.h"

#include <QElapsedTimer>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>

class ArtworkImageProvider;
class QNetworkReply;

// Native Android MediaSessionManager + NotificationListenerService backend.
// Mirrors MediaRemoteBackend's QML API so all views, lyrics, and controls work
// identically on Android.
class AndroidMediaBackend final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(QString title READ title NOTIFY trackChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY trackChanged)
    Q_PROPERTY(QString album READ album NOTIFY trackChanged)
    Q_PROPERTY(QString source READ source NOTIFY trackChanged)
    Q_PROPERTY(QString artwork READ artwork NOTIFY trackChanged)
    // True while artwork is still the last song's cover.
    Q_PROPERTY(bool artworkPending READ artworkPending NOTIFY trackChanged)
    // The side of a wide window the cover should touch: -1 left, 1 right, 0 neither.
    Q_PROPERTY(double artworkLean READ artworkLean NOTIFY trackChanged)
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
    // Whether changing the volume changes what is heard.
    Q_PROPERTY(bool volumeAvailable READ volumeAvailable NOTIFY volumeChanged)

public:
    explicit AndroidMediaBackend(ArtworkImageProvider *artworkProvider, QObject *parent = nullptr);
    ~AndroidMediaBackend() override;

    void start();
    void reloadProviderLyrics();
    void stop();
    void setBackgrounded(bool backgrounded);

    QString title() const { return m_title; }
    QString artist() const { return m_artist; }
    QString album() const { return m_album; }
    QString source() const { return m_source; }
    // What the player calls the song, where it tells: an address or an ID of its own.
    QString songLink() const { return m_songLink; }
    // The person's own cover, else the player's, else the last song's while the new one loads.
    QString artwork() const
    {
        const QString own = songArtwork();
        return own.isEmpty() ? m_artworkHold.url() : own;
    }
    double artworkLean() const;
    bool artworkPending() const { return !m_artworkHold.url().isEmpty(); }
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
    bool controlsAvailable() const { return m_controlsAvailable || m_following; }
    double volume() const { return m_volume; }
    bool volumeAvailable() const { return m_volumeAvailable; }

    Q_INVOKABLE double livePosition() const;
    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE void refresh();
    // Picks up the person's own lyrics or cover for the current song after they changed.
    void songFilesChanged(const QString &kind, const QString &title, const QString &artist);
    // Shows another device's song (from DeviceSync) until this one plays something itself.
    void follow(const QVariantMap &song);
    void unfollow();
    bool isFollowing() const { return m_following; }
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
    // A button pressed while following: for the device that plays.
    void remoteCommand(const QString &name, double value);

private:
    void pollBridge();
    void applyStateJson(const QString &json);
    void publishIdle(bool hasPermission);
    void fetchArtworkUri(const QString &uri);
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
    bool loadSavedLyrics(const QString &title, const QString &artist);
    void loadSavedArtwork();
    QString songArtwork() const { return m_customArtworkUrl.isEmpty() ? m_artworkUrl : m_customArtworkUrl; }
    void syncSystemVolume();
    void tick();

    ArtworkImageProvider *m_artworkProvider = nullptr;
    LyricsProvider m_lyricsProvider;
    QNetworkAccessManager m_net;
    QPointer<QNetworkReply> m_artworkReply;

    qint64 m_lastRevision = -1;
    bool m_following = false;
    bool m_applyingFollow = false;
    QString m_ownState; // what this device last said while following
    QByteArray m_followCover;
    qint64 m_lastArtworkRevision = -1;
    QString m_lastArtworkUri;
    bool m_hasPermission = true;
    int m_volumePollCounter = 0;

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
    QString m_songLink;
    QString m_artworkUrl;
    QString m_customArtworkUrl; // the person's own cover, shown instead
    ArtworkHold m_artworkHold{[this]() { emit trackChanged(); }};
    QVariantList m_lyrics;
    double m_position = 0.0;
    double m_anchorPosition = 0.0;
    double m_duration = 0.0;
    double m_playbackRate = 0.0;
    bool m_playing = false;
    bool m_controlsAvailable = false;
    double m_volume = 0.85;
    bool m_volumeAvailable = true;
    QElapsedTimer m_sinceVolumeSet;

    QElapsedTimer m_clock;
    QTimer m_tickTimer;
};
