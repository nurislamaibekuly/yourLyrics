#pragma once

#include <QByteArray>
#include <QElapsedTimer>
#include <QImage>
#include <QJsonObject>
#include <QList>
#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QUrl>
#include <QVariantList>

#include <functional>

// The songs and lyrics the person starred, with what is needed to play them again: the song's page in
// Apple Music and its Spotify ID. Kept in the app's own data, apart from the listening history,
// so clearing that leaves them. Nothing changes in the person's Apple Music or Spotify account.
class Favorites final : public QObject
{
    Q_OBJECT
    // Goes up when a song or lyric was added, removed or completed.
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(int count READ count NOTIFY changed)

public:
    struct Now {
        QString title;
        QString artist;
        QString album;
        double duration = 0;
        QString source; // the player's own id
        QString link;   // what the player calls the song, where it tells
        bool coverReady = false;
        bool playing = false;
        double position = 0;
    };
    using Fetch = std::function<QByteArray(const QUrl &url)>;
    using Open = std::function<bool(const QUrl &url)>;
    using Done = std::function<void(const QString &output)>; // empty when it failed
    using Script = std::function<void(const QString &source, const QStringList &arguments, const Done &done)>;

    // An empty folder means the app's own.
    explicit Favorites(const QString &folder = {}, QObject *parent = nullptr);

    void follow(std::function<Now()> now, std::function<QImage()> cover);
    // For playing a song from a saved lyric on.
    void setControls(std::function<void(double seconds)> seek, std::function<void()> resume)
    { m_seek = std::move(seek); m_resume = std::move(resume); }
    void setFetch(Fetch fetch) { m_fetch = std::move(fetch); } // called on another thread
    void setOpen(Open open) { m_open = std::move(open); }
    void setScript(Script script) { m_script = std::move(script); } // AppleScript, on macOS only

    int revision() const { return m_revision; }
    int count() const { return int(m_songs.size()); }
    Q_INVOKABLE bool has(const QString &title, const QString &artist) const;
    // Stars the song that is on, or takes its star away. True when it has one now.
    Q_INVOKABLE bool toggleCurrent();
    // For songs in the list: one that was just removed comes back as it was.
    Q_INVOKABLE void set(const QString &title, const QString &artist, bool on);
    // Newest first.
    Q_INVOKABLE QVariantList songs() const;
    Q_INVOKABLE void play(const QString &title, const QString &artist);

    // One line or several, divided by line breaks. `start` is where in the song they begin.
    Q_INVOKABLE bool hasLyric(const QString &title, const QString &artist, const QString &text) const;
    // True when it is saved now.
    Q_INVOKABLE bool toggleLyric(const QString &title, const QString &artist, const QString &text, double start);
    // For lyrics in the list: one that was just removed comes back as it was.
    Q_INVOKABLE void setLyric(const QString &title, const QString &artist, const QString &text, bool on);
    // Newest first.
    Q_INVOKABLE QVariantList lyrics() const;
    // Plays the song from there on.
    Q_INVOKABLE void playLyric(const QString &title, const QString &artist, const QString &text);

    // "spotify:track:ID", its web address or what Spotify says on Linux; else empty.
    static QString spotifyIdFrom(const QString &link);

signals:
    void changed();
    // Why a song could not be played, in words for the person.
    void playFailed(const QString &message);

private:
    struct Song {
        QString title;
        QString artist;
        QString album;
        double duration = 0;
        qint64 at = 0;
        QString source;
        QString spotifyId;
        QString appleId;
        QString appleUrl;
    };
    struct Lyric {
        Song song; // its `at` is when the lyric was saved
        QString text;
        double start = 0;
    };
    struct Found {
        bool answered = false; // false when it could not be asked
        QString id;
        QString url;
        QByteArray cover;
    };
    int indexOf(const QString &title, const QString &artist) const;
    int lyricAt(const QString &title, const QString &artist, const QString &text) const;
    // What is known about the song, from the player if it is on and from what was saved before.
    Song described(const QString &title, const QString &artist) const;
    const Song *known(const QString &title, const QString &artist) const;
    void update(const Song &song, const std::function<void(Song &)> &change);
    void lookUp(const Song &song);
    void start(const Song &song);
    void followJump();
    static QJsonObject written(const Song &song);
    static Song read(const QJsonObject &row);
    void load();
    void save();
    void note();
    QString coverFile(const QString &title, const QString &artist) const;
    void keepCover(const QString &title, const QString &artist, const QImage &cover);
    void askSpotify(const Song &song);
    void findOnApple(const Song &song, std::function<void()> then = {});
    static Found searchApple(const Fetch &fetch, const Song &song, bool wantsCover);
    void playOnSpotify(const Song &song);
    void playOnApple(const Song &song);
    void openApple(const Song &song);
    void open(const QUrl &url, const QString &failure);

    QString m_folder;
    int m_revision = 0;
    QList<Song> m_songs;
    QList<Song> m_removed; // until the app closes
    QList<Lyric> m_lyrics;
    QList<Lyric> m_removedLyrics;
    // The lyric a song that is about to start should go to.
    struct Jump {
        QString song;
        QString before; // what was on
        double start = 0;
        int tries = 0;
        QElapsedTimer since;  // pressing it
        QElapsedTimer sought;
    } m_jump;
    QTimer m_jumpTimer;
    std::function<void(double)> m_seek;
    std::function<void()> m_resume;
    std::function<Now()> m_now;
    std::function<QImage()> m_cover;
    Fetch m_fetch;
    Open m_open;
    Script m_script;
};
