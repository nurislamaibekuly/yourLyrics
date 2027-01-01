#include "playhistory.h"

#include <QCryptographicHash>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <cmath>

namespace {

constexpr int kKeepDays = 400;
constexpr int kCoverSide = 320;
constexpr double kCountsAfter = 30.0; // seconds, or half of a shorter song

QString ownFolder()
{
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // The app itself is installed as yourLyrics/yourLyrics there, where Qt would put its data.
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/yourLyrics-history");
#else
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
        + QStringLiteral("/history");
#endif
}

QString identity(const QString &title, const QString &artist)
{
    return title.trimmed().toLower() + QLatin1Char('\x1f') + artist.trimmed().toLower();
}

} // namespace

PlayHistory::PlayHistory(const QString &folder, QObject *parent)
    : QObject(parent)
    , m_folder(folder.isEmpty() ? ownFolder() : folder)
    , m_enabled(m_settings.value(QStringLiteral("history/enabled"), true).toBool())
{
    load();
    m_timer.setInterval(1000);
    connect(&m_timer, &QTimer::timeout, this, [this]() {
        if (m_now)
            heard(m_now(), m_clock.restart() / 1000.0);
    });
}

void PlayHistory::setEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;
    finish();
    m_enabled = enabled;
    m_settings.setValue(QStringLiteral("history/enabled"), enabled);
    emit enabledChanged();
}

void PlayHistory::follow(std::function<Now()> now, std::function<QImage()> cover)
{
    m_now = std::move(now);
    m_cover = std::move(cover);
}

void PlayHistory::setPlaying(bool playing)
{
    if (playing == m_timer.isActive())
        return;
    if (playing) {
        m_clock.start();
        m_timer.start();
    } else {
        m_timer.stop();
    }
}

bool PlayHistory::counted() const
{
    const double needed = m_duration > 0 ? std::min(kCountsAfter, m_duration / 2) : kCountsAfter;
    return !m_current.title.isEmpty() && m_current.seconds >= needed;
}

void PlayHistory::heard(const Now &now, double seconds, const QDateTime &when)
{
    // Without an artist it is rarely a song. Players also go blank between two songs.
    if (!m_enabled || now.title.trimmed().isEmpty() || now.artist.trimmed().isEmpty())
        return;
    const bool same = identity(now.title, now.artist) == identity(m_current.title, m_current.artist);
    // Back at the start after nearly reaching the end: on repeat, so it counts again.
    const bool again = same && m_duration > 0 && m_position > m_duration * 0.8 && now.position < m_duration * 0.2;
    if (!same || again) {
        finish();
        m_current = {when.toSecsSinceEpoch(), now.title, now.artist, now.album, 0, {}};
        m_coverKept = false;
        seconds = 0; // most of it belonged to the song before
    }
    m_position = now.position;
    m_duration = now.duration;
    if (!now.playing)
        return;
    // The computer may have slept since the last look.
    const bool was = counted();
    m_current.seconds += std::clamp(seconds, 0.0, 3.0);
    if (!counted())
        return;
    if (now.coverReady)
        keepCover();
    if (!was)
        changed();
}

void PlayHistory::finish()
{
    if (counted())
        append(m_current);
    m_current = {};
    m_position = 0;
    m_duration = 0;
}

void PlayHistory::lineReplayed(const QString &title, const QString &artist, const QString &line)
{
    const QString text = line.simplified().left(200);
    if (!m_enabled || text.isEmpty() || title.trimmed().isEmpty())
        return;
    append({QDateTime::currentSecsSinceEpoch(), title, artist, {}, 0, text});
}

void PlayHistory::changed()
{
    ++m_revision;
    emit revisionChanged();
}

QString PlayHistory::coverFile(const QString &title, const QString &artist) const
{
    return m_folder + QStringLiteral("/covers/")
        + QString::fromLatin1(QCryptographicHash::hash(identity(title, artist).toUtf8(),
                                                       QCryptographicHash::Sha1).toHex())
        + QStringLiteral(".jpg");
}

void PlayHistory::keepCover()
{
    if (m_coverKept || !m_cover)
        return;
    const QString path = coverFile(m_current.title, m_current.artist);
    if (!QFile::exists(path)) {
        const QImage cover = m_cover();
        if (cover.isNull())
            return; // looked for again a second later
        QDir().mkpath(m_folder + QStringLiteral("/covers"));
        const int side = std::min(cover.width(), cover.height());
        const QImage square = cover.copy((cover.width() - side) / 2, (cover.height() - side) / 2, side, side)
            .scaled(kCoverSide, kCoverSide, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
            .convertToFormat(QImage::Format_RGB888);
        QSaveFile file(path);
        if (file.open(QIODevice::WriteOnly) && square.save(&file, "JPG", 86))
            file.commit();
    }
    m_coverKept = true;
}

void PlayHistory::append(const Entry &entry)
{
    m_entries.append(entry);
    QJsonObject json{
        {QStringLiteral("at"), entry.at},
        {QStringLiteral("title"), entry.title},
        {QStringLiteral("artist"), entry.artist},
    };
    if (!entry.line.isEmpty()) {
        json.insert(QStringLiteral("line"), entry.line);
    } else {
        json.insert(QStringLiteral("album"), entry.album);
        json.insert(QStringLiteral("seconds"), std::round(entry.seconds));
    }
    // One line per play, so a crash can't damage the ones before it.
    QDir().mkpath(m_folder);
    QFile file(m_folder + QStringLiteral("/plays.jsonl"));
    if (!file.open(QIODevice::Append)
        || file.write(QJsonDocument(json).toJson(QJsonDocument::Compact) + '\n') < 0)
        qWarning() << "[history] could not be saved:" << file.errorString();
    changed();
}

void PlayHistory::load()
{
    const QString path = m_folder + QStringLiteral("/plays.jsonl");
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return;
    const qint64 oldest = QDateTime::currentDateTime().addDays(-kKeepDays).toSecsSinceEpoch();
    QByteArray kept;
    bool dropped = false;
    while (!file.atEnd()) {
        const QByteArray row = file.readLine().trimmed();
        if (row.isEmpty())
            continue;
        const QJsonObject json = QJsonDocument::fromJson(row).object();
        Entry entry;
        entry.at = json.value(QStringLiteral("at")).toInteger();
        entry.title = json.value(QStringLiteral("title")).toString();
        entry.artist = json.value(QStringLiteral("artist")).toString();
        entry.album = json.value(QStringLiteral("album")).toString();
        entry.seconds = json.value(QStringLiteral("seconds")).toDouble();
        entry.line = json.value(QStringLiteral("line")).toString();
        if (entry.at < oldest || entry.title.isEmpty()) {
            dropped = true;
            continue;
        }
        kept += row + '\n';
        m_entries.append(entry);
    }
    file.close();
    if (!dropped)
        return;
    QSaveFile fresh(path);
    if (!fresh.open(QIODevice::WriteOnly) || fresh.write(kept) != kept.size() || !fresh.commit())
        return;
    // Covers of songs that are no longer in there.
    QSet<QString> used;
    for (const Entry &entry : std::as_const(m_entries))
        used.insert(QFileInfo(coverFile(entry.title, entry.artist)).fileName());
    QDir covers(m_folder + QStringLiteral("/covers"));
    for (const QString &name : covers.entryList({QStringLiteral("*.jpg")}, QDir::Files)) {
        if (!used.contains(name))
            covers.remove(name);
    }
}

void PlayHistory::clear()
{
    m_entries.clear();
    m_current = {};
    m_position = 0;
    m_duration = 0;
    QFile::remove(m_folder + QStringLiteral("/plays.jsonl"));
    QDir(m_folder + QStringLiteral("/covers")).removeRecursively();
    changed();
}

int PlayHistory::plays(const QString &title, const QString &artist) const
{
    const QString song = identity(title, artist);
    const auto isIt = [&song](const Entry &entry) {
        return entry.line.isEmpty() && identity(entry.title, entry.artist) == song;
    };
    return int(std::count_if(m_entries.cbegin(), m_entries.cend(), isIt)) + (counted() && isIt(m_current) ? 1 : 0);
}

QVariantMap PlayHistory::week(int back) const
{
    return weekOf(QDate::currentDate().addDays(-7 * std::max(0, back)));
}

QVariantMap PlayHistory::weekOf(const QDate &today, const QDateTime &now) const
{
    const QLocale locale;
    const QDate from = today.addDays(-((today.dayOfWeek() - int(locale.firstDayOfWeek()) + 7) % 7));
    const QDate to = from.addDays(6);

    struct Tally {
        QString title;
        QString artist;
        QString line;
        int count = 0;
        double seconds = 0;
        qint64 last = 0;
    };
    QHash<QString, Tally> songs, artists, lines;
    QList<double> days(7, 0.0);
    double seconds = 0;
    int plays = 0;
    bool earlier = false;
    // The week before, up to the same moment.
    const qint64 beforeFrom = from.addDays(-7).startOfDay().toSecsSinceEpoch();
    const qint64 beforeTo = std::min(now, to.addDays(1).startOfDay()).addDays(-7).toSecsSinceEpoch();
    double secondsBefore = 0;
    QSet<QString> known;      // songs from before this week
    QSet<QDate> listened;     // every day with a play, for days in a row
    QHash<QString, Tally> inOneDay;
    QHash<QString, QSet<QString>> songsOf;
    QList<double> parts(4, 0.0); // night, morning, afternoon, evening

    const auto add = [](QHash<QString, Tally> &into, const QString &key, const Entry &entry) {
        Tally &tally = into[key];
        tally.title = entry.title;
        tally.artist = entry.artist;
        tally.line = entry.line;
        ++tally.count;
        tally.seconds += entry.seconds;
        tally.last = std::max(tally.last, entry.at);
    };
    const auto take = [&](const Entry &entry) {
        const QDateTime at = QDateTime::fromSecsSinceEpoch(entry.at);
        const QDate day = at.date();
        const QString song = identity(entry.title, entry.artist);
        if (day > to)
            return;
        if (entry.line.isEmpty())
            listened.insert(day);
        if (day < from) {
            earlier = true;
            if (entry.line.isEmpty()) {
                known.insert(song);
                if (entry.at >= beforeFrom && entry.at < beforeTo)
                    secondsBefore += entry.seconds;
            }
            return;
        }
        if (!entry.line.isEmpty()) {
            add(lines, song + QLatin1Char('\x1f') + entry.line.toLower(), entry);
            return;
        }
        add(songs, song, entry);
        add(artists, entry.artist.trimmed().toLower(), entry);
        add(inOneDay, song + QLatin1Char('\x1f') + QString::number(day.toJulianDay()), entry);
        songsOf[entry.artist.trimmed().toLower()].insert(song);
        days[from.daysTo(day)] += entry.seconds;
        const int hour = at.time().hour();
        parts[hour < 5 || hour >= 22 ? 0 : hour < 12 ? 1 : hour < 17 ? 2 : 3] += entry.seconds;
        seconds += entry.seconds;
        ++plays;
    };
    for (const Entry &entry : m_entries)
        take(entry);
    if (counted())
        take(m_current);

    // Most played first, then longest, then latest.
    const auto top = [](const QHash<QString, Tally> &from, int limit) {
        QList<Tally> list = from.values();
        std::sort(list.begin(), list.end(), [](const Tally &a, const Tally &b) {
            if (a.count != b.count) return a.count > b.count;
            if (int(a.seconds) != int(b.seconds)) return a.seconds > b.seconds;
            if (a.last != b.last) return a.last > b.last;
            return a.title < b.title;
        });
        return list.mid(0, limit);
    };
    const auto starred = [this](const Tally &tally) { return m_isFavorite && m_isFavorite(tally.title, tally.artist); };
    int favoritePlays = 0;
    int favoriteSongs = 0;
    for (const Tally &tally : std::as_const(songs)) {
        if (!starred(tally))
            continue;
        favoritePlays += tally.count;
        ++favoriteSongs;
    }
    const auto shown = [this, &starred](const QList<Tally> &list) {
        QVariantList rows;
        for (const Tally &tally : list) {
            const QString cover = coverFile(tally.title, tally.artist);
            rows.append(QVariantMap{
                {QStringLiteral("title"), tally.title},
                {QStringLiteral("artist"), tally.artist},
                {QStringLiteral("line"), tally.line},
                {QStringLiteral("count"), tally.count},
                {QStringLiteral("favorite"), starred(tally)},
                {QStringLiteral("cover"), QFile::exists(cover) ? QUrl::fromLocalFile(cover).toString() : QString()},
            });
        }
        return rows;
    };
    QVariantList perDay;
    for (int i = 0; i < 7; ++i)
        perDay.append(QVariantMap{
            {QStringLiteral("name"), locale.dayName(from.addDays(i).dayOfWeek(), QLocale::NarrowFormat)},
            {QStringLiteral("minutes"), days[i] / 60.0},
        });

    // An artist is shown by the cover of their song that was played most.
    const QList<Tally> ranked = top(songs, int(songs.size()));
    QVariantList topArtists;
    for (const Tally &artist : top(artists, 3)) {
        const QString key = artist.artist.trimmed().toLower();
        const auto best = std::find_if(ranked.cbegin(), ranked.cend(), [&key](const Tally &song) {
            return song.artist.trimmed().toLower() == key;
        });
        QVariantMap row = shown({best != ranked.cend() ? *best : artist}).first().toMap();
        row.insert(QStringLiteral("count"), artist.count);
        row.insert(QStringLiteral("songCount"), int(songsOf.value(key).size()));
        row.insert(QStringLiteral("minutes"), int(std::round(artist.seconds / 60.0)));
        topArtists.append(row);
    }

    const int newSongs = int(std::count_if(ranked.cbegin(), ranked.cend(), [&known](const Tally &song) {
        return !known.contains(identity(song.title, song.artist));
    }));
    // Today still has time to join in.
    QDate last = std::min(to, now.date());
    if (last == now.date() && !listened.contains(last))
        last = last.addDays(-1);
    int streak = 0;
    while (listened.contains(last.addDays(-streak)))
        ++streak;
    const int part = int(std::max_element(parts.cbegin(), parts.cend()) - parts.cbegin());
    QVariantMap onRepeat;
    const QList<Tally> repeats = top(inOneDay, 1);
    if (!repeats.isEmpty() && repeats.first().count >= 3) {
        onRepeat = shown(repeats).first().toMap();
        onRepeat.insert(QStringLiteral("day"), locale.dayName(
            QDateTime::fromSecsSinceEpoch(repeats.first().last).date().dayOfWeek(), QLocale::LongFormat));
    }

    const QString pattern = QStringLiteral("d MMM");
    return {
        {QStringLiteral("range"), locale.toString(from, pattern) + QStringLiteral(" – ") + locale.toString(to, pattern)},
        {QStringLiteral("file"), QStringLiteral("yourLyrics recap ") + from.toString(Qt::ISODate) + QStringLiteral(".png")},
        {QStringLiteral("minutes"), int(std::round(seconds / 60.0))},
        {QStringLiteral("plays"), plays},
        {QStringLiteral("songCount"), int(songs.size())},
        {QStringLiteral("artistCount"), int(artists.size())},
        {QStringLiteral("favoritePlays"), favoritePlays},
        {QStringLiteral("favoriteSongs"), favoriteSongs},
        {QStringLiteral("songs"), shown(top(songs, 5))},
        {QStringLiteral("artists"), topArtists},
        {QStringLiteral("minutesBefore"), int(std::round(secondsBefore / 60.0))},
        {QStringLiteral("newSongs"), earlier ? newSongs : 0},
        {QStringLiteral("streak"), streak},
        {QStringLiteral("dayPart"), QStringList{QStringLiteral("Night"), QStringLiteral("Morning"),
                                                QStringLiteral("Afternoon"), QStringLiteral("Evening")}.at(part)},
        {QStringLiteral("dayPartShare"), seconds > 0 ? int(std::round(parts[part] / seconds * 100)) : 0},
        {QStringLiteral("onRepeat"), onRepeat},
        {QStringLiteral("fromAt"), from.startOfDay().toSecsSinceEpoch()},
        {QStringLiteral("toAt"), to.addDays(1).startOfDay().toSecsSinceEpoch()},
        {QStringLiteral("lines"), shown(top(lines, 2))},
        {QStringLiteral("days"), perDay},
        {QStringLiteral("earlier"), earlier},
    };
}
