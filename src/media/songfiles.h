#pragma once

#include <QObject>
#include <QString>
#include <QUrl>

// The person's own files for a song: lyrics, a cover and an animated cover. They are
// copied into the app's data, so they stay when the original moves, and are used again
// whenever the same song plays. Clearing the lyrics cache leaves them alone.
class SongFiles final : public QObject
{
    Q_OBJECT

    // Goes up with every change, for bindings that call nameOf().
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)
    // The same for shownTitle() and shownArtist().
    Q_PROPERTY(int namesRevision READ namesRevision NOTIFY namesRevisionChanged)

public:
    // The source in LyricsProvider's per-song choice that means "my own file".
    static constexpr auto lyricsSourceId = "file";

    explicit SongFiles(QObject *parent = nullptr);

    int revision() const { return m_revision; }
    int namesRevision() const { return m_namesRevision; }

    // kind is "lyrics", "artwork" or "animated". Empty if there is none.
    static QString path(const QString &kind, const QString &title, const QString &artist);
    static QString name(const QString &kind, const QString &title, const QString &artist);
    static bool sameSong(const QString &title, const QString &artist,
                         const QString &otherTitle, const QString &otherArtist);

    Q_INVOKABLE QString nameOf(const QString &kind, const QString &title, const QString &artist) const
    {
        return name(kind, title, artist);
    }
    // Asks for a file and keeps it for this song.
    Q_INVOKABLE void pick(const QString &kind, const QString &title, const QString &artist);
    Q_INVOKABLE void add(const QString &kind, const QUrl &file, const QString &title, const QString &artist);
    Q_INVOKABLE void remove(const QString &kind, const QString &title, const QString &artist);

    // The title and artist to show: the person's own if they changed them, else the
    // player's. Everything else keeps using the player's, which identify the song.
    Q_INVOKABLE QString shownTitle(const QString &title, const QString &artist) const;
    Q_INVOKABLE QString shownArtist(const QString &title, const QString &artist) const;
    // An empty name goes back to the player's.
    Q_INVOKABLE void setShownNames(const QString &shownTitle, const QString &shownArtist,
                                   const QString &title, const QString &artist);

signals:
    void revisionChanged();
    void namesRevisionChanged();
    void changed(const QString &kind, const QString &title, const QString &artist);
    void failed(const QString &message);

private:
    void commit(const QString &kind, const QString &file, const QString &name,
                const QString &title, const QString &artist);
    void checkVideo(const QString &kind, const QString &file, const QString &name,
                    const QString &title, const QString &artist);
    void announce(const QString &kind, const QString &title, const QString &artist);

    int m_revision = 0;
    int m_namesRevision = 0;
};
