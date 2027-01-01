#pragma once

#include <QDate>
#include <QDateTime>
#include <QElapsedTimer>
#include <QImage>
#include <QList>
#include <QObject>
#include <QSettings>
#include <QString>
#include <QTimer>
#include <QVariantMap>

#include <functional>

// Which songs were played and for how long, for the weekly recap. It is kept in the app's
// own data on this device and never sent anywhere. Turning it off stops adding to it.
class PlayHistory final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // Goes up when there is something new to show.
    Q_PROPERTY(int revision READ revision NOTIFY revisionChanged)

public:
    struct Now {
        QString title;
        QString artist;
        QString album;
        double position = 0;
        double duration = 0;
        bool playing = false;
        bool coverReady = false;
    };

    // An empty folder means the app's own.
    explicit PlayHistory(const QString &folder = {}, QObject *parent = nullptr);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);
    int revision() const { return m_revision; }

    // Asks the player what is on, every second while it plays.
    void follow(std::function<Now()> now, std::function<QImage()> cover);
    // Tells which songs are starred, for the recap.
    void setFavorites(std::function<bool(const QString &title, const QString &artist)> isFavorite)
    { m_isFavorite = std::move(isFavorite); }
    void setPlaying(bool playing);
    // One look at the player, `seconds` after the last one.
    void heard(const Now &now, double seconds, const QDateTime &when = QDateTime::currentDateTime());
    // Writes down the song that is on. Also called on quitting.
    void finish();

    // The line was sung already and was asked for again.
    Q_INVOKABLE void lineReplayed(const QString &title, const QString &artist, const QString &line);

    // The week that many weeks ago: 0 is this one.
    Q_INVOKABLE QVariantMap week(int back) const;
    // `now` matters for the week that isn't over: only as much of the one before is compared.
    QVariantMap weekOf(const QDate &today, const QDateTime &now = QDateTime::currentDateTime()) const;
    // How often this song was played, as far back as the history goes.
    Q_INVOKABLE int plays(const QString &title, const QString &artist) const;
    Q_INVOKABLE void clear();

signals:
    void enabledChanged();
    void revisionChanged();

private:
    struct Entry {
        qint64 at = 0; // seconds since 1970, when it started
        QString title;
        QString artist;
        QString album;
        double seconds = 0;
        QString line; // set for a replayed line, which is not a play
    };
    void load();
    void append(const Entry &entry);
    bool counted() const;
    void keepCover();
    QString coverFile(const QString &title, const QString &artist) const;
    void changed();

    QString m_folder;
    QSettings m_settings;
    bool m_enabled = true;
    int m_revision = 0;
    QList<Entry> m_entries;
    Entry m_current;
    double m_duration = 0;
    double m_position = 0;
    bool m_coverKept = false;
    std::function<Now()> m_now;
    std::function<QImage()> m_cover;
    std::function<bool(const QString &, const QString &)> m_isFavorite;
    QTimer m_timer;
    QElapsedTimer m_clock;
};
