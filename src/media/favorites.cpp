#include "favorites.h"

#include "lyrics/artistmatch.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUrlQuery>

#include <algorithm>
#include <cmath>

namespace {

constexpr int kCoverSide = 320;
constexpr int kJumpWaits = 45000; // ms for the song to start, which may take a press in the player
constexpr int kJumpSettles = 2500; // ms in which a player that just started may still ignore it

QString ownFolder()
{
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // The app itself is installed as yourLyrics/yourLyrics there, where Qt would put its data.
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/yourLyrics-favorites");
#else
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
        + QStringLiteral("/favorites");
#endif
}

QString identity(const QString &title, const QString &artist)
{
    return title.trimmed().toLower() + QLatin1Char('\x1f') + artist.trimmed().toLower();
}

// Without "(feat. X)" and the like, which players and catalogues write differently.
QString withoutGuests(const QString &title)
{
    static const QRegularExpression guests(
        QStringLiteral("\\s*[\\(\\[](?:feat|ft|featuring|with)\\b[^\\)\\]]*[\\)\\]]"),
        QRegularExpression::CaseInsensitiveOption);
    return QString(title).remove(guests);
}

bool isSpotify(const QString &source) { return source.contains(QLatin1String("spotify"), Qt::CaseInsensitive); }

} // namespace

Favorites::Favorites(const QString &folder, QObject *parent)
    : QObject(parent)
    , m_folder(folder.isEmpty() ? ownFolder() : folder)
{
    load();
    m_jumpTimer.setInterval(300);
    connect(&m_jumpTimer, &QTimer::timeout, this, &Favorites::followJump);
    connect(this, &Favorites::playFailed, &m_jumpTimer, &QTimer::stop);
}

void Favorites::follow(std::function<Now()> now, std::function<QImage()> cover)
{
    m_now = std::move(now);
    m_cover = std::move(cover);
}

int Favorites::indexOf(const QString &title, const QString &artist) const
{
    const QString key = identity(title, artist);
    for (int i = 0; i < m_songs.size(); ++i) {
        if (identity(m_songs[i].title, m_songs[i].artist) == key)
            return i;
    }
    return -1;
}

bool Favorites::has(const QString &title, const QString &artist) const
{
    return indexOf(title, artist) >= 0;
}

bool Favorites::toggleCurrent()
{
    const Now now = m_now ? m_now() : Now{};
    if (now.title.trimmed().isEmpty() || now.artist.trimmed().isEmpty())
        return false;
    if (has(now.title, now.artist)) {
        set(now.title, now.artist, false);
        return false;
    }
    set(now.title, now.artist, true);
    Song &song = m_songs.last();
    const qint64 at = song.at;
    song = described(now.title, now.artist);
    song.at = at;
    save();
    if (now.coverReady && m_cover)
        keepCover(song.title, song.artist, m_cover());
    // A copy: the answers arrive later, when the list may have changed.
    const Song asked = song;
    note();
    lookUp(asked);
    return true;
}

Favorites::Song Favorites::described(const QString &title, const QString &artist) const
{
    Song song{title, artist, {}, 0, QDateTime::currentSecsSinceEpoch(), {}, {}, {}, {}};
    if (const Song *before = known(title, artist)) {
        const qint64 at = song.at;
        song = *before;
        song.at = at;
    }
    const Now now = m_now ? m_now() : Now{};
    if (identity(now.title, now.artist) != identity(title, artist))
        return song;
    song.title = now.title;
    song.artist = now.artist;
    song.album = now.album;
    song.duration = now.duration;
    song.source = now.source;
    const QString spotifyId = spotifyIdFrom(now.link);
    if (!spotifyId.isEmpty())
        song.spotifyId = spotifyId;
    return song;
}

const Favorites::Song *Favorites::known(const QString &title, const QString &artist) const
{
    const int at = indexOf(title, artist);
    if (at >= 0)
        return &m_songs[at];
    const QString key = identity(title, artist);
    for (const Lyric &lyric : m_lyrics) {
        if (identity(lyric.song.title, lyric.song.artist) == key)
            return &lyric.song;
    }
    return nullptr;
}

void Favorites::update(const Song &song, const std::function<void(Song &)> &change)
{
    const QString key = identity(song.title, song.artist);
    for (Song &each : m_songs) {
        if (identity(each.title, each.artist) == key)
            change(each);
    }
    for (Lyric &each : m_lyrics) {
        if (identity(each.song.title, each.song.artist) == key)
            change(each.song);
    }
}

void Favorites::lookUp(const Song &song)
{
    if (song.spotifyId.isEmpty() && isSpotify(song.source))
        askSpotify(song);
    if (song.appleId.isEmpty())
        findOnApple(song);
}

void Favorites::set(const QString &title, const QString &artist, bool on)
{
    const int at = indexOf(title, artist);
    if (on == (at >= 0))
        return;
    if (on) {
        Song song{title, artist, {}, 0, QDateTime::currentSecsSinceEpoch(), {}, {}, {}, {}};
        for (int i = 0; i < m_removed.size(); ++i) {
            if (identity(m_removed[i].title, m_removed[i].artist) == identity(title, artist)) {
                song = m_removed.takeAt(i);
                break;
            }
        }
        m_songs.append(song);
    } else {
        m_removed.append(m_songs.takeAt(at));
    }
    save();
    note();
}

void Favorites::note()
{
    ++m_revision;
    emit changed();
}

int Favorites::lyricAt(const QString &title, const QString &artist, const QString &text) const
{
    const QString key = identity(title, artist);
    const QString words = text.simplified().toLower();
    for (int i = 0; i < m_lyrics.size(); ++i) {
        const Lyric &lyric = m_lyrics[i];
        if (lyric.text.simplified().toLower() == words && identity(lyric.song.title, lyric.song.artist) == key)
            return i;
    }
    return -1;
}

bool Favorites::hasLyric(const QString &title, const QString &artist, const QString &text) const
{
    return lyricAt(title, artist, text) >= 0;
}

bool Favorites::toggleLyric(const QString &title, const QString &artist, const QString &text, double start)
{
    if (title.trimmed().isEmpty() || artist.trimmed().isEmpty() || text.trimmed().isEmpty())
        return false;
    if (hasLyric(title, artist, text)) {
        setLyric(title, artist, text, false);
        return false;
    }
    const Song song = described(title, artist);
    m_lyrics.append({song, text.trimmed().left(1000), std::max(0.0, start)});
    save();
    const Now now = m_now ? m_now() : Now{};
    if (now.coverReady && m_cover && identity(now.title, now.artist) == identity(title, artist))
        keepCover(song.title, song.artist, m_cover());
    note();
    lookUp(song);
    return true;
}

void Favorites::setLyric(const QString &title, const QString &artist, const QString &text, bool on)
{
    const int at = lyricAt(title, artist, text);
    if (on == (at >= 0))
        return;
    if (!on) {
        m_removedLyrics.append(m_lyrics.takeAt(at));
    } else {
        const QString key = identity(title, artist);
        int found = -1;
        for (int i = 0; i < m_removedLyrics.size(); ++i) {
            const Lyric &lyric = m_removedLyrics[i];
            if (lyric.text == text && identity(lyric.song.title, lyric.song.artist) == key)
                found = i;
        }
        if (found < 0)
            return;
        m_lyrics.append(m_removedLyrics.takeAt(found));
    }
    save();
    note();
}

QVariantList Favorites::lyrics() const
{
    QList<Lyric> list = m_lyrics;
    std::reverse(list.begin(), list.end());
    std::stable_sort(list.begin(), list.end(), [](const Lyric &a, const Lyric &b) { return a.song.at > b.song.at; });
    QVariantList rows;
    for (const Lyric &lyric : std::as_const(list)) {
        const QString cover = coverFile(lyric.song.title, lyric.song.artist);
        rows.append(QVariantMap{
            {QStringLiteral("title"), lyric.song.title},
            {QStringLiteral("artist"), lyric.song.artist},
            {QStringLiteral("text"), lyric.text},
            {QStringLiteral("at"), lyric.song.at},
            {QStringLiteral("cover"), QFile::exists(cover) ? QUrl::fromLocalFile(cover).toString() : QString()},
        });
    }
    return rows;
}

QVariantList Favorites::songs() const
{
    QList<Song> list = m_songs;
    std::reverse(list.begin(), list.end()); // of two from the same second, the later one first
    std::stable_sort(list.begin(), list.end(), [](const Song &a, const Song &b) { return a.at > b.at; });
    QVariantList rows;
    for (const Song &song : std::as_const(list)) {
        const QString cover = coverFile(song.title, song.artist);
        rows.append(QVariantMap{
            {QStringLiteral("title"), song.title},
            {QStringLiteral("artist"), song.artist},
            {QStringLiteral("cover"), QFile::exists(cover) ? QUrl::fromLocalFile(cover).toString() : QString()},
        });
    }
    return rows;
}

QString Favorites::spotifyIdFrom(const QString &link)
{
    static const QRegularExpression id(
        QStringLiteral("^(?:spotify:track:|https?://open\\.spotify\\.com/(?:intl-[a-z]+/)?track/|/com/spotify/track/)([A-Za-z0-9]{22})(?:[?#].*)?$"));
    return id.match(link.trimmed()).captured(1);
}

QString Favorites::coverFile(const QString &title, const QString &artist) const
{
    return m_folder + QStringLiteral("/covers/")
        + QString::fromLatin1(QCryptographicHash::hash(identity(title, artist).toUtf8(),
                                                       QCryptographicHash::Sha1).toHex())
        + QStringLiteral(".jpg");
}

void Favorites::keepCover(const QString &title, const QString &artist, const QImage &cover)
{
    if (cover.isNull())
        return;
    QDir().mkpath(m_folder + QStringLiteral("/covers"));
    const int side = std::min(cover.width(), cover.height());
    const QImage square = cover.copy((cover.width() - side) / 2, (cover.height() - side) / 2, side, side)
        .scaled(kCoverSide, kCoverSide, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
        .convertToFormat(QImage::Format_RGB888);
    QSaveFile file(coverFile(title, artist));
    if (file.open(QIODevice::WriteOnly) && square.save(&file, "JPG", 86))
        file.commit();
}

QJsonObject Favorites::written(const Song &song)
{
    return {
        {QStringLiteral("title"), song.title},
        {QStringLiteral("artist"), song.artist},
        {QStringLiteral("album"), song.album},
        {QStringLiteral("duration"), song.duration},
        {QStringLiteral("at"), song.at},
        {QStringLiteral("source"), song.source},
        {QStringLiteral("spotifyId"), song.spotifyId},
        {QStringLiteral("appleId"), song.appleId},
        {QStringLiteral("appleUrl"), song.appleUrl},
    };
}

Favorites::Song Favorites::read(const QJsonObject &row)
{
    return {
        row.value(QStringLiteral("title")).toString(),
        row.value(QStringLiteral("artist")).toString(),
        row.value(QStringLiteral("album")).toString(),
        row.value(QStringLiteral("duration")).toDouble(),
        row.value(QStringLiteral("at")).toInteger(),
        row.value(QStringLiteral("source")).toString(),
        row.value(QStringLiteral("spotifyId")).toString(),
        row.value(QStringLiteral("appleId")).toString(),
        row.value(QStringLiteral("appleUrl")).toString(),
    };
}

void Favorites::save()
{
    QJsonArray songs;
    for (const Song &song : std::as_const(m_songs))
        songs.append(written(song));
    QJsonArray lyrics;
    for (const Lyric &lyric : std::as_const(m_lyrics)) {
        QJsonObject row = written(lyric.song);
        row.insert(QStringLiteral("text"), lyric.text);
        row.insert(QStringLiteral("start"), lyric.start);
        lyrics.append(row);
    }
    const QByteArray json = QJsonDocument(QJsonObject{{QStringLiteral("songs"), songs},
                                                      {QStringLiteral("lyrics"), lyrics}}).toJson();
    QDir().mkpath(m_folder);
    QSaveFile file(m_folder + QStringLiteral("/favorites.json"));
    if (!file.open(QIODevice::WriteOnly) || file.write(json) != json.size() || !file.commit())
        qWarning() << "[favorites] could not be saved:" << file.errorString();
}

void Favorites::load()
{
    const QString path = m_folder + QStringLiteral("/favorites.json");
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return;
    QJsonParseError error;
    const QJsonDocument json = QJsonDocument::fromJson(file.readAll(), &error);
    file.close();
    if (error.error != QJsonParseError::NoError) {
        // Set aside, or the next star would write over whatever can still be rescued.
        qWarning() << "[favorites] could not be read:" << error.errorString();
        QFile::rename(path, path + QStringLiteral(".damaged-")
                                + QString::number(QDateTime::currentSecsSinceEpoch()));
        return;
    }
    QSet<QString> covers;
    for (const QJsonValue &value : json.object().value(QStringLiteral("songs")).toArray()) {
        const Song song = read(value.toObject());
        if (song.title.isEmpty() || has(song.title, song.artist))
            continue;
        m_songs.append(song);
        covers.insert(QFileInfo(coverFile(song.title, song.artist)).fileName());
    }
    for (const QJsonValue &value : json.object().value(QStringLiteral("lyrics")).toArray()) {
        const QJsonObject row = value.toObject();
        const Lyric lyric{read(row), row.value(QStringLiteral("text")).toString(), row.value(QStringLiteral("start")).toDouble()};
        if (lyric.song.title.isEmpty() || lyric.text.isEmpty() || hasLyric(lyric.song.title, lyric.song.artist, lyric.text))
            continue;
        m_lyrics.append(lyric);
        covers.insert(QFileInfo(coverFile(lyric.song.title, lyric.song.artist)).fileName());
    }
    // Covers of songs removed last time.
    QDir folder(m_folder + QStringLiteral("/covers"));
    for (const QString &name : folder.entryList({QStringLiteral("*.jpg")}, QDir::Files)) {
        if (!covers.contains(name))
            folder.remove(name);
    }
}

// On macOS the system isn't told Spotify's ID for a song, only Spotify itself knows it.
void Favorites::askSpotify(const Song &song)
{
    if (!m_script)
        return;
    const QString script = QStringLiteral(
        "tell application \"Spotify\" to get (id of current track) & linefeed & (name of current track)");
    m_script(script, {}, [self = QPointer<Favorites>(this), song](const QString &output) {
        if (!self)
            return;
        const QString id = spotifyIdFrom(output.section(QLatin1Char('\n'), 0, 0));
        const QString name = output.section(QLatin1Char('\n'), 1).trimmed();
        // The next song may have started meanwhile.
        if (id.isEmpty() || !self->known(song.title, song.artist) || name.compare(song.title.trimmed(), Qt::CaseInsensitive) != 0)
            return;
        self->update(song, [&id](Song &each) { each.spotifyId = id; });
        self->save();
        self->note();
    });
}

Favorites::Found Favorites::searchApple(const Fetch &fetch, const Song &song, bool wantsCover)
{
    Found found;
    const QString own = QLocale::territoryToCode(QLocale::system().territory()).toLower();
    QStringList stores;
    if (own.size() == 2)
        stores.append(own);
    if (!stores.contains(QStringLiteral("us")))
        stores.append(QStringLiteral("us"));
    const QString title = NameMatch::normalized(song.title);
    const QString shortTitle = NameMatch::normalized(withoutGuests(song.title));
    for (const QString &store : std::as_const(stores)) {
        QUrl url(QStringLiteral("https://itunes.apple.com/search"));
        QUrlQuery query;
        query.addQueryItem(QStringLiteral("term"), QString::fromLatin1(
            QUrl::toPercentEncoding(withoutGuests(song.title) + QLatin1Char(' ') + song.artist)));
        query.addQueryItem(QStringLiteral("entity"), QStringLiteral("song"));
        query.addQueryItem(QStringLiteral("limit"), QStringLiteral("25"));
        query.addQueryItem(QStringLiteral("country"), store);
        url.setQuery(query);
        const QJsonDocument answer = QJsonDocument::fromJson(fetch(url));
        if (!answer.isObject())
            continue;
        found.answered = true;
        double best = 0;
        QString cover;
        for (const QJsonValue &value : answer.object().value(QStringLiteral("results")).toArray()) {
            const QJsonObject row = value.toObject();
            const qint64 id = row.value(QStringLiteral("trackId")).toInteger();
            const QString name = row.value(QStringLiteral("trackName")).toString();
            const double artist = NameMatch::artist(row.value(QStringLiteral("artistName")).toString(), song.artist);
            double score = NameMatch::normalized(name) == title ? 3
                : NameMatch::normalized(withoutGuests(name)) == shortTitle ? 2.5 : 0;
            if (id <= 0 || score == 0 || artist == 0)
                continue;
            score += artist;
            // The same name can be a live take or a remix: the length tells.
            const double off = std::abs(row.value(QStringLiteral("trackTimeMillis")).toDouble() / 1000 - song.duration);
            if (song.duration > 0)
                score += off < 3 ? 2 : off > 12 ? -2 : 0;
            if (!song.album.isEmpty() && NameMatch::normalized(row.value(QStringLiteral("collectionName")).toString())
                    == NameMatch::normalized(song.album))
                score += 1;
            if (score > best) {
                best = score;
                found.id = QString::number(id);
                found.url = row.value(QStringLiteral("trackViewUrl")).toString();
                cover = row.value(QStringLiteral("artworkUrl100")).toString();
            }
        }
        if (found.id.isEmpty())
            continue;
        if (wantsCover && !cover.isEmpty())
            found.cover = fetch(QUrl(cover.replace(QStringLiteral("100x100"), QStringLiteral("600x600"))));
        break;
    }
    return found;
}

void Favorites::findOnApple(const Song &song, std::function<void()> then)
{
    if (!m_fetch) {
        if (then)
            then();
        return;
    }
    const bool wantsCover = !QFile::exists(coverFile(song.title, song.artist));
    QThreadPool::globalInstance()->start([self = QPointer<Favorites>(this), fetch = m_fetch, song, wantsCover,
                                          then = std::move(then)]() {
        const Found found = searchApple(fetch, song, wantsCover);
        // The app may be gone by now.
        if (!QCoreApplication::instance())
            return;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, found, song, then]() {
            if (!self)
                return;
            if (!found.id.isEmpty() && self->known(song.title, song.artist)) {
                self->update(song, [&found](Song &each) { each.appleId = found.id; each.appleUrl = found.url; });
                if (!found.cover.isEmpty())
                    self->keepCover(song.title, song.artist, QImage::fromData(found.cover));
                self->save();
                self->note();
            }
            if (then)
                then();
        }, Qt::QueuedConnection);
    });
}

void Favorites::play(const QString &title, const QString &artist)
{
    const int at = indexOf(title, artist);
    if (at < 0)
        return;
    m_jumpTimer.stop();
    start(Song(m_songs[at]));
}

void Favorites::start(const Song &song)
{
    if (isSpotify(song.source))
        playOnSpotify(song);
    else
        playOnApple(song);
}

void Favorites::playLyric(const QString &title, const QString &artist, const QString &text)
{
    const int at = lyricAt(title, artist, text);
    if (at < 0)
        return;
    const Lyric lyric = m_lyrics[at];
    const Now now = m_now ? m_now() : Now{};
    const QString song = identity(lyric.song.title, lyric.song.artist);
    m_jumpTimer.stop();
    if (m_seek && identity(now.title, now.artist) == song) {
        m_seek(lyric.start);
        if (!now.playing && m_resume)
            m_resume();
        return;
    }
    m_jump = {song, identity(now.title, now.artist), lyric.start, 0, {}, {}};
    m_jump.since.start();
    if (m_seek && m_now && lyric.start > 1)
        m_jumpTimer.start();
    start(lyric.song);
}

// Players start a song at its beginning, so once it is on it is taken to the lyric.
void Favorites::followJump()
{
    const Now now = m_now();
    const QString song = identity(now.title, now.artist);
    if (song != m_jump.song) {
        // Something else was put on, or the song went by.
        const bool other = !now.title.trimmed().isEmpty() && song != m_jump.before;
        if (other || m_jump.tries > 0 || m_jump.since.elapsed() > kJumpWaits)
            m_jumpTimer.stop();
        return;
    }
    if (!now.playing) {
        if (m_jump.since.elapsed() > kJumpWaits)
            m_jumpTimer.stop();
        return;
    }
    if (m_jump.tries > 0 && m_jump.sought.elapsed() > kJumpSettles) {
        m_jumpTimer.stop();
        return;
    }
    const bool there = now.position > m_jump.start - 3;
    if (m_jump.tries == 0 || (!there && m_jump.tries < 3 && m_jump.sought.elapsed() > 900)) {
        ++m_jump.tries;
        m_jump.sought.start();
        m_seek(m_jump.start);
    }
}

void Favorites::open(const QUrl &url, const QString &failure)
{
    if (!m_open || !m_open(url))
        emit playFailed(failure);
}

void Favorites::playOnSpotify(const Song &song)
{
    const QString failure = QStringLiteral("Spotify couldn't be opened.");
    if (song.spotifyId.isEmpty()) {
        // Windows doesn't say which song it is, so Spotify looks for it.
        open(QUrl(QStringLiteral("spotify:search:")
                  + QString::fromLatin1(QUrl::toPercentEncoding(song.title + QLatin1Char(' ') + song.artist))), failure);
        return;
    }
    const QString uri = QStringLiteral("spotify:track:") + song.spotifyId;
    if (!m_script) {
        open(QUrl(uri), failure);
        return;
    }
    m_script(QStringLiteral("on run argv\ntell application \"Spotify\" to play track (item 1 of argv)\nreturn \"playing\"\nend run"),
             {uri}, [self = QPointer<Favorites>(this), uri, failure](const QString &output) {
        if (self && output.trimmed() != QLatin1String("playing"))
            self->open(QUrl(uri), failure);
    });
}

void Favorites::playOnApple(const Song &song)
{
    if (!m_script || song.source != QLatin1String("com.apple.Music")) {
        openApple(song);
        return;
    }
    // Music only takes orders for songs in the library. Others open on their page.
    m_script(QStringLiteral(
        "on run argv\n"
        "set theTitle to item 1 of argv\n"
        "set theArtist to item 2 of argv\n"
        "tell application \"Music\"\n"
        "set found to (every track of library playlist 1 whose name is theTitle and artist is theArtist)\n"
        "if found is {} then return \"none\"\n"
        "play (item 1 of found)\n"
        "end tell\n"
        "return \"playing\"\n"
        "end run"),
        {song.title, song.artist}, [self = QPointer<Favorites>(this), song](const QString &output) {
        if (self && output.trimmed() != QLatin1String("playing"))
            self->openApple(song);
    });
}

void Favorites::openApple(const Song &song)
{
    const auto go = [this](const QString &address) {
        QUrl url(address);
#ifdef Q_OS_MACOS
        // Straight to the app; the web address would stop in the browser.
        if (url.host() == QLatin1String("music.apple.com"))
            url.setScheme(QStringLiteral("music"));
#endif
        open(url, QStringLiteral("Apple Music couldn't be opened."));
    };
    if (!song.appleUrl.isEmpty()) {
        go(song.appleUrl);
        return;
    }
    // It couldn't be looked up when it was starred, perhaps without a connection.
    findOnApple(song, [this, go, song]() {
        const Song *found = known(song.title, song.artist);
        if (found && !found->appleUrl.isEmpty())
            go(found->appleUrl);
        else
            emit playFailed(QStringLiteral("This song couldn't be found in Apple Music."));
    });
}
