#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVector>

// A small stand-in for the native now-playing providers used by the Electron
// app. The macOS UI is being ported first, so this exposes the same shape of
// data the QML layer needs without committing to a media backend yet.
//
// Replace this class (or feed its properties from MediaRemote) when the
// playback integration lands. Nothing in the QML reads a global singleton, so
// the swap is a context-property change in main.cpp.
class MockNowPlaying final : public QObject {
    Q_OBJECT

    Q_PROPERTY(QString title READ title NOTIFY trackChanged)
    Q_PROPERTY(QString artist READ artist NOTIFY trackChanged)
    Q_PROPERTY(QString album READ album NOTIFY trackChanged)
    Q_PROPERTY(QString source READ source NOTIFY trackChanged)
    Q_PROPERTY(QString artwork READ artwork NOTIFY trackChanged)
    Q_PROPERTY(QVariantList lyrics READ lyrics NOTIFY trackChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY trackChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(bool controlsAvailable READ controlsAvailable NOTIFY trackChanged)
    Q_PROPERTY(double volume READ volume NOTIFY volumeChanged)

public:
    struct LyricLine {
        double time;
        QString text;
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
    double position() const;
    double duration() const;
    bool playing() const;
    bool controlsAvailable() const;
    double volume() const;

    Q_INVOKABLE void togglePlay();
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void next();
    Q_INVOKABLE void previous();
    Q_INVOKABLE void seek(double seconds);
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
