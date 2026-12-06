#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QUrl>
#include <QVariantList>
#include <QVector>

// Built-in mock now-playing backend for testing. Exposes word-by-word timed
// lyrics (with sustained emphasis words, duets, and instrumental interludes)
// plus a high-resolution livePosition() clock.
class MockNowPlaying final : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString title READ title NOTIFY trackChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY trackChanged)
    Q_PROPERTY(QString album READ album NOTIFY trackChanged)
    Q_PROPERTY(QString source READ source NOTIFY trackChanged)
    Q_PROPERTY(QString artwork READ artwork NOTIFY trackChanged)
    Q_PROPERTY(QVariantList lyrics READ lyrics NOTIFY trackChanged)
    Q_PROPERTY(QString lyricsSource READ lyricsSource CONSTANT)
    Q_PROPERTY(bool lyricsLocal READ lyricsLocal CONSTANT)
    Q_PROPERTY(QString lyricsWriters READ lyricsWriters CONSTANT)
    Q_PROPERTY(QString lyricsSyncer READ lyricsSyncer CONSTANT)
    Q_PROPERTY(QString lyricsSyncerUrl READ lyricsSyncerUrl CONSTANT)
    Q_PROPERTY(QString lyricsUploader READ lyricsUploader CONSTANT)
    Q_PROPERTY(QString lyricsUploaderUrl READ lyricsUploaderUrl CONSTANT)
    Q_PROPERTY(QString lyricsDiscordName READ lyricsDiscordName CONSTANT)
    Q_PROPERTY(QString lyricsDiscordUrl READ lyricsDiscordUrl CONSTANT)
    Q_PROPERTY(bool lyricsLoading READ lyricsLoading CONSTANT)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY trackChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(bool controlsAvailable READ controlsAvailable NOTIFY trackChanged)
    Q_PROPERTY(double volume READ volume NOTIFY volumeChanged)

public:
    struct LyricWord {
        QString text;
        double time;
        double end;
    };

    struct LyricLine {
        double time;
        double end;
        QString text;
        QVector<LyricWord> words;
        QString voice;
        QString backgroundText;
        QVector<LyricWord> backgroundWords;
        bool backgroundBefore = false;
    };

    struct Track {
        QString title;
        QString artist;
        QString album;
        QString source;
        QString artwork;
        double duration;
        QVector<LyricLine> lyrics;
    };

    explicit MockNowPlaying(QObject *parent = nullptr);

    QString title() const;
    QString artist() const;
    QString album() const;
    QString source() const;
    QString artwork() const;
    QVariantList lyrics() const;
    QString lyricsSource() const { return QString(); }
    bool lyricsLocal() const { return false; }
    QString lyricsWriters() const { return QString(); }
    QString lyricsSyncer() const { return QString(); }
    QString lyricsSyncerUrl() const { return QString(); }
    QString lyricsUploader() const { return QString(); }
    QString lyricsUploaderUrl() const { return QString(); }
    QString lyricsDiscordName() const { return QString(); }
    QString lyricsDiscordUrl() const { return QString(); }
    bool lyricsLoading() const { return false; }
    double position() const;
    double duration() const;
    bool playing() const;
    bool controlsAvailable() const;
    double volume() const;

    Q_INVOKABLE double livePosition() const;
    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE void refresh() {}
    Q_INVOKABLE bool loadLocalLyricsFile(const QUrl &) { return false; }
    Q_INVOKABLE void setVolume(double fraction);
    Q_INVOKABLE QString formatTime(double seconds) const;

signals:
    void trackChanged();
    void positionChanged();
    void playingChanged();
    void volumeChanged();

private:
    void loadTrack(int index, bool keepPlaying);
    void tick();

    QVector<Track> m_tracks;
    int m_index = 0;
    double m_position = 0.0;
    bool m_playing = true;
    double m_volume = 0.85;
    QElapsedTimer m_clock;
    QVariantList m_lyrics;
};
