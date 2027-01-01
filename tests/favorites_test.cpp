// Starring songs, finding them in Apple Music and Spotify, and playing them again.
// c++ -std=c++20 tests/favorites_test.cpp src/media/favorites.cpp src/lyrics/artistmatch.cpp moc_favorites.cpp (with Qt6Gui)
#include "../src/media/favorites.h"

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QTemporaryDir>

#include <atomic>
#include <cstdio>

static int failed = 0;
static int checks = 0;
static void check(bool ok, const char *what)
{
    ++checks;
    if (!ok) {
        std::printf("FAIL %s\n", what);
        ++failed;
    }
}
template <typename Ready>
static bool waitFor(Ready ready)
{
    QElapsedTimer clock;
    clock.start();
    while (!ready() && clock.elapsed() < 3000)
        QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
    return ready();
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QTemporaryDir dir;
    const QString id = QStringLiteral("4cOdK2wGLETKBW3PvgPWqT");

    check(Favorites::spotifyIdFrom(QStringLiteral("spotify:track:") + id) == id, "Spotify's own address");
    check(Favorites::spotifyIdFrom(QStringLiteral("https://open.spotify.com/intl-de/track/") + id + QStringLiteral("?si=1")) == id, "its web address");
    check(Favorites::spotifyIdFrom(QStringLiteral("/com/spotify/track/") + id) == id, "what it says on Linux");
    check(Favorites::spotifyIdFrom(QStringLiteral("spotify:episode:") + id).isEmpty(), "a podcast is no song");
    check(Favorites::spotifyIdFrom(QStringLiteral("CF5A6EAD-ECC9-4958-A265-1987B4565421")).isEmpty(), "nor is a random id");

    Favorites::Now now;
    QImage cover(400, 300, QImage::Format_RGB32);
    cover.fill(Qt::blue);
    std::atomic<int> asked{0};
    const auto song = [](int trackId, const char *name, const char *artist, int ms, const char *album) {
        return QStringLiteral("{\"trackId\":%1,\"trackName\":\"%2\",\"artistName\":\"%3\",\"trackTimeMillis\":%4,"
                              "\"collectionName\":\"%5\",\"trackViewUrl\":\"https://music.apple.com/us/album/x/1?i=%1\"}")
            .arg(trackId).arg(QString::fromUtf8(name), QString::fromUtf8(artist)).arg(ms).arg(QString::fromUtf8(album));
    };
    const QByteArray answer = QStringLiteral("{\"results\":[%1]}").arg(QStringList{
        song(1, "One More Time", "Somebody Else", 320000, "Discovery"),
        song(2, "One More Time (Live)", "Daft Punk", 320000, "Discovery"),
        song(3, "One More Time", "Daft Punk", 235000, "Short"),
        song(4, "One More Time (feat. Romanthony)", "Daft Punk", 320400, "Discovery"),
    }.join(QLatin1Char(','))).toUtf8();
    QList<QUrl> opened;
    QStringList scripts;
    QString reply;
    const auto setUp = [&](Favorites &favorites, bool online, bool scripted) {
        favorites.follow([&]() { return now; }, [&]() { return cover; });
        favorites.setFetch([&, online](const QUrl &) { ++asked; return online ? answer : QByteArray(); });
        favorites.setOpen([&](const QUrl &url) { opened.append(url); return true; });
        if (scripted)
            favorites.setScript([&](const QString &source, const QStringList &arguments, const Favorites::Done &done) {
                scripts.append(source + arguments.join(QLatin1Char('|')));
                done(reply);
            });
    };
    const auto page = [&]() { return opened.isEmpty() ? QString() : opened.takeLast().toString(); };

    {
        Favorites favorites(dir.path());
        setUp(favorites, true, false);
        now = {QStringLiteral("No song playing"), {}, {}, 0, {}, {}, false};
        check(!favorites.toggleCurrent() && favorites.count() == 0, "nothing to star when nothing plays");

        now = {QStringLiteral("One More Time"), QStringLiteral("Daft Punk"), QStringLiteral("Discovery"), 320, QStringLiteral("com.apple.Music"), {}, true};
        check(favorites.toggleCurrent(), "a star on");
        check(favorites.has(QStringLiteral("one more time "), QStringLiteral("DAFT PUNK")), "in any spelling");
        check(!favorites.songs().first().toMap().value(QStringLiteral("cover")).toString().isEmpty(), "its cover is kept");
        check(waitFor([&]() { return favorites.revision() >= 3; }), "found in the catalogue");
        favorites.play(now.title, now.artist);
        check(page().endsWith(QLatin1String("music.apple.com/us/album/x/1?i=4")), "the right artist, take and length");

        now = {QStringLiteral("Veridis Quo"), QStringLiteral("Daft Punk"), {}, 345, QStringLiteral("spotify"), QStringLiteral("spotify:track:") + id, false};
        favorites.toggleCurrent();
        check(favorites.songs().first().toMap().value(QStringLiteral("title")).toString() == now.title && favorites.count() == 2, "the newest comes first");
        favorites.play(now.title, now.artist);
        check(page() == QStringLiteral("spotify:track:") + id, "Spotify plays by its own id");

        now = {QStringLiteral("A & B / C?"), QStringLiteral("Ü"), {}, 0, QStringLiteral("Spotify.exe"), {}, false};
        favorites.toggleCurrent();
        favorites.play(now.title, now.artist);
        check(opened.takeLast().toEncoded() == "spotify:search:A%20%26%20B%20%2F%20C%3F%20%C3%9C", "without an id it searches");

        favorites.set(QStringLiteral("Veridis Quo"), QStringLiteral("Daft Punk"), false);
        check(!favorites.has(QStringLiteral("Veridis Quo"), QStringLiteral("Daft Punk")), "a star off");
        favorites.set(QStringLiteral("Veridis Quo"), QStringLiteral("Daft Punk"), true);
        favorites.play(QStringLiteral("Veridis Quo"), QStringLiteral("Daft Punk"));
        check(page() == QStringLiteral("spotify:track:") + id, "and on again, with its id");
        favorites.set(QStringLiteral("A & B / C?"), QStringLiteral("Ü"), false);
        waitFor([&]() { return asked >= 3; });
    }
    {
        Favorites favorites(dir.path());
        setUp(favorites, false, true);
        check(favorites.count() == 2, "still there after a restart");

        reply = QStringLiteral("playing\n");
        favorites.play(QStringLiteral("One More Time"), QStringLiteral("Daft Punk"));
        check(opened.isEmpty() && scripts.takeLast().endsWith(QLatin1String("One More Time|Daft Punk")), "Music plays it from the library");
        reply = QStringLiteral("none\n");
        favorites.play(QStringLiteral("One More Time"), QStringLiteral("Daft Punk"));
        check(page().contains(QLatin1String("i=4")), "or shows its page");

        // Spotify on macOS: asked for the id, and only believed about the same song.
        now = {QStringLiteral("Aerodynamic"), QStringLiteral("Daft Punk"), {}, 0, QStringLiteral("com.spotify.client"), {}, false};
        reply = QStringLiteral("spotify:track:%1\nAnother Song\n").arg(id);
        favorites.toggleCurrent();
        reply.clear();
        favorites.play(now.title, now.artist);
        check(page().startsWith(QLatin1String("spotify:search:")), "the next song's id isn't taken");
        favorites.toggleCurrent();
        reply = QStringLiteral("spotify:track:%1\nAerodynamic\n").arg(id);
        favorites.toggleCurrent();
        reply.clear();
        favorites.play(now.title, now.artist);
        check(page() == QStringLiteral("spotify:track:") + id, "its own is, and is used if Spotify can't be told");

        // Starred without a connection.
        now = {QStringLiteral("Nowhere"), QStringLiteral("Nobody"), {}, 0, QStringLiteral("firefox"), {}, false};
        QString problem;
        QObject::connect(&favorites, &Favorites::playFailed, &app, [&](const QString &message) { problem = message; });
        favorites.toggleCurrent();
        favorites.play(now.title, now.artist);
        check(waitFor([&]() { return !problem.isEmpty(); }) && opened.isEmpty(), "says so when it can't be found");
    }
    {
        // Lyrics: kept apart from the songs, and played from where they are sung.
        QTemporaryDir place;
        QList<double> sought;
        int resumed = 0;
        const QString text = QStringLiteral("first line\nsecond line");
        {
            Favorites favorites(place.path());
            setUp(favorites, true, false);
            favorites.setControls([&](double seconds) { sought.append(seconds); now.position = seconds; }, [&]() { ++resumed; });
            now = {QStringLiteral("One More Time"), QStringLiteral("Daft Punk"), QStringLiteral("Discovery"), 320,
                   QStringLiteral("spotify"), QStringLiteral("spotify:track:") + id, true, true, 10};
            check(favorites.toggleLyric(now.title, now.artist, text, 62.5) && favorites.count() == 0, "a lyric is saved, its song isn't starred");
            check(favorites.hasLyric(QStringLiteral("one more time"), now.artist, QStringLiteral("First line second line")), "known in any spelling");
            check(!favorites.lyrics().first().toMap().value(QStringLiteral("cover")).toString().isEmpty(), "with its cover");
            check(!favorites.toggleLyric(now.title, {}, text, 1) && !favorites.toggleLyric(now.title, now.artist, QStringLiteral(" "), 1), "nothing without words or an artist");
            waitFor([&]() { return favorites.revision() >= 2; });
        }
        Favorites favorites(place.path());
        setUp(favorites, true, false);
        favorites.setControls([&](double seconds) { sought.append(seconds); now.position = seconds; }, [&]() { ++resumed; });
        check(favorites.lyrics().size() == 1 && favorites.lyrics().first().toMap().value(QStringLiteral("text")).toString() == text
                  && !favorites.lyrics().first().toMap().value(QStringLiteral("cover")).toString().isEmpty(), "still there after a restart");
        now.playing = false;
        favorites.playLyric(now.title, now.artist, text);
        check(sought == QList<double>{62.5} && resumed == 1 && opened.isEmpty(), "the song that is on goes there and plays");

        const Favorites::Now mine = now;
        now = {QStringLiteral("Other"), QStringLiteral("Them"), {}, 100, QStringLiteral("spotify"), {}, false, true, 50};
        sought.clear();
        favorites.playLyric(mine.title, mine.artist, text);
        check(page() == QStringLiteral("spotify:track:") + id && sought.isEmpty(), "another song is put on first");
        now = mine;
        now.playing = true;
        now.position = 0;
        check(waitFor([&]() { return !sought.isEmpty(); }) && sought.first() == 62.5, "and then goes to the lyric");
        now.position = 1; // the player started over
        check(waitFor([&]() { return sought.size() == 2; }), "again if the player missed it");

        now = {QStringLiteral("Other"), QStringLiteral("Them"), {}, 100, QStringLiteral("spotify"), {}, false, true, 50};
        favorites.playLyric(mine.title, mine.artist, text);
        page();
        now.title = QStringLiteral("A third");
        QElapsedTimer clock;
        clock.start();
        waitFor([&]() { return clock.elapsed() > 700; });
        now = mine;
        now.playing = true;
        now.position = 0;
        clock.restart();
        waitFor([&]() { return clock.elapsed() > 700; });
        check(sought.size() == 2, "not when something else was put on meanwhile");

        favorites.setLyric(mine.title, mine.artist, text, false);
        check(favorites.lyrics().isEmpty(), "removed");
        favorites.setLyric(mine.title, mine.artist, text, true);
        favorites.playLyric(mine.title, mine.artist, text);
        check(favorites.lyrics().size() == 1 && sought.last() == 62.5, "and back as it was");
    }
    {
        QFile file(dir.filePath(QStringLiteral("favorites.json")));
        check(file.open(QIODevice::WriteOnly) && file.write("{\"songs\": [") > 0, "a damaged file");
        file.close();
        Favorites favorites(dir.path());
        check(favorites.count() == 0 && QDir(dir.path()).entryList({QStringLiteral("*.damaged-*")}).size() == 1, "is set aside, not written over");
    }
    std::printf("%d checks, %d failed\n", checks, failed);
    return failed ? 1 : 0;
}
