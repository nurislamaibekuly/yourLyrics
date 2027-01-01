// What counts as a play, and what the weekly recap makes of it.
// c++ -std=c++20 tests/play_history_test.cpp src/media/playhistory.cpp moc_playhistory.cpp (with Qt6Gui)
#include "../src/media/playhistory.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QStandardPaths>
#include <QTemporaryDir>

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

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    QCoreApplication::setOrganizationName(QStringLiteral("yl-history-test"));
    QCoreApplication::setApplicationName(QStringLiteral("yl-history-test"));
    QTemporaryDir dir;
    const QDateTime noon(QDate::currentDate(), QTime(12, 0));

    const auto play = [&](PlayHistory &history, const char *title, const char *artist, int seconds,
                          QDateTime when, double duration = 200, double from = 0) {
        for (int s = 0; s <= seconds; ++s)
            history.heard({QString::fromUtf8(title), QString::fromUtf8(artist), {}, from + s, duration, true, true}, 1, when.addSecs(s));
    };
    const auto songs = [](const QVariantMap &week) { return week.value(QStringLiteral("songs")).toList(); };
    const auto count = [&](const QVariantMap &week, int i) { return songs(week).value(i).toMap().value(QStringLiteral("count")).toInt(); };

    {
        PlayHistory history(dir.path());
        history.setEnabled(true);
        QImage cover(400, 300, QImage::Format_RGB32);
        cover.fill(Qt::red);
        history.follow({}, [&]() { return cover; });

        play(history, "Skipped", "A", 20, noon);
        play(history, "Once", "A", 60, noon);
        play(history, "Short", "B", 11, noon, 20);
        check(history.week(0).value(QStringLiteral("plays")).toInt() == 2, "skips don't count, half a short song does, the one on does");

        play(history, "Loop", "C", 199, noon);
        play(history, "Loop", "C", 199, noon);
        play(history, "Loop", "C", 40, noon);
        check(count(history.week(0), 0) == 3, "a song on repeat counts each time");
        check(history.plays(QStringLiteral("LOOP"), QStringLiteral("c")) == 3, "and in all, the one on too");
        history.setFavorites([](const QString &title, const QString &) { return title == QLatin1String("Loop") || title == QLatin1String("Once"); });
        check(history.week(0).value(QStringLiteral("favoritePlays")).toInt() == 4
                  && history.week(0).value(QStringLiteral("favoriteSongs")).toInt() == 2
                  && songs(history.week(0)).first().toMap().value(QStringLiteral("favorite")).toBool(), "how often the favorites were played");

        // Winding back in the middle is still the same play.
        play(history, "Wound", "D", 60, noon);
        play(history, "Wound", "D", 60, noon);
        history.heard({}, 1, noon);
        history.heard({QStringLiteral("Wound"), {}, {}, 0, 200, true, true}, 1, noon);
        play(history, "wound ", "D", 10, noon, 200, 70);
        play(history, "Paused", "E", 5, noon);
        for (int i = 0; i < 100; ++i)
            history.heard({QStringLiteral("Paused"), QStringLiteral("E"), {}, 5, 200, false, true}, 1, noon);
        history.finish();
        const QVariantMap week = history.week(0);
        int wound = 0, paused = 0;
        for (const QVariant &song : songs(week)) {
            const QVariantMap map = song.toMap();
            if (map.value(QStringLiteral("title")).toString().trimmed().toLower() == QLatin1String("wound"))
                wound = map.value(QStringLiteral("count")).toInt();
            paused += map.value(QStringLiteral("title")).toString() == QLatin1String("Paused");
        }
        check(wound == 1, "winding back, a blank moment and another spelling are one play");
        check(paused == 0, "time on pause isn't heard");
        check(songs(week).first().toMap().value(QStringLiteral("cover")).toString().startsWith(QLatin1String("file:")), "covers are kept");
        // 60 + 11 + 199 + 199 + 40 + 130 seconds
        check(std::abs(week.value(QStringLiteral("minutes")).toInt() - 11) <= 1, "minutes add up");

        history.lineReplayed(QStringLiteral("Loop"), QStringLiteral("C"), QStringLiteral("la  la"));
        history.lineReplayed(QStringLiteral("Loop"), QStringLiteral("C"), QStringLiteral("La la"));
        history.lineReplayed(QStringLiteral("Loop"), QStringLiteral("C"), QStringLiteral("na na"));
        history.lineReplayed(QStringLiteral("Loop"), QStringLiteral("C"), QStringLiteral("  "));
        const QVariantList lines = history.week(0).value(QStringLiteral("lines")).toList();
        check(lines.size() == 2 && lines.first().toMap().value(QStringLiteral("count")).toInt() == 2, "replayed lines are counted");
        check(history.week(0).value(QStringLiteral("plays")) == week.value(QStringLiteral("plays")), "lines aren't plays");

        play(history, "Older", "F", 60, noon.addDays(-7));
        history.finish();
        check(songs(history.week(1)).size() == 1 && history.week(0).value(QStringLiteral("earlier")).toBool()
              && !history.week(1).value(QStringLiteral("earlier")).toBool(), "last week is its own page");

        history.setEnabled(false);
        play(history, "Secret", "G", 60, noon);
        history.finish();
        check(songs(history.week(0)) == songs(week), "nothing is kept while it is off");
        history.setEnabled(true);
        play(history, "Ancient", "H", 60, noon.addDays(-500));
        history.finish();
    }
    {
        QFile file(dir.filePath(QStringLiteral("plays.jsonl")));
        if (file.open(QIODevice::Append))
            file.write("{\"at\": 17"); // cut off in the middle
    }
    {
        PlayHistory history(dir.path());
        check(count(history.week(0), 0) == 3 && songs(history.week(1)).size() == 1, "it is there after a restart");
        QFile file(dir.filePath(QStringLiteral("plays.jsonl")));
        check(file.open(QIODevice::ReadOnly) && !file.readAll().contains("Ancient"), "plays over a year old are dropped");
        check(QDir(dir.filePath(QStringLiteral("covers"))).entryList(QDir::Files).size() == 5, "and so are their covers");
        history.clear();
        check(songs(history.week(0)).isEmpty() && !QFile::exists(dir.filePath(QStringLiteral("plays.jsonl"))), "clearing removes it all");
    }
    {
        // A Thursday at noon, against the week before up to its Thursday noon.
        QTemporaryDir place;
        PlayHistory history(place.path());
        history.setEnabled(true);
        const QDate first = QDate(2026, 11, 12).addDays(-((QDate(2026, 11, 12).dayOfWeek() - int(QLocale().firstDayOfWeek()) + 7) % 7));
        const auto at = [&](int day, int hour) { return QDateTime(first.addDays(day), QTime(hour, 0)); };
        play(history, "Known", "A", 180, at(-7, 9));
        play(history, "Known", "A", 180, at(-5, 9));
        play(history, "Later", "A", 180, at(-1, 20)); // after this moment a week ago
        play(history, "Known", "A", 190, at(0, 20));
        for (int i = 0; i < 4; ++i)
            play(history, "Again", "B", 190, at(1, 19).addSecs(i * 200), 200);
        play(history, "Fresh", "A", 190, at(2, 9));
        history.finish();
        const QVariantMap week = history.weekOf(first.addDays(3), at(3, 12));
        check(week.value(QStringLiteral("minutesBefore")).toInt() == 6, "only as much of last week is compared");
        check(history.weekOf(first.addDays(3), at(20, 12)).value(QStringLiteral("minutesBefore")).toInt() == 9, "all of it once the week is over");
        check(week.value(QStringLiteral("newSongs")).toInt() == 2, "songs never played before");
        check(week.value(QStringLiteral("streak")).toInt() == 4, "days in a row, from last week on, today still open");
        check(week.value(QStringLiteral("dayPart")).toString() == QLatin1String("Evening") && week.value(QStringLiteral("dayPartShare")).toInt() == 83, "the time of day");
        const QVariantMap repeat = week.value(QStringLiteral("onRepeat")).toMap();
        check(repeat.value(QStringLiteral("title")).toString() == QLatin1String("Again") && repeat.value(QStringLiteral("count")).toInt() == 4
                  && repeat.value(QStringLiteral("day")).toString() == QLocale().dayName(first.addDays(1).dayOfWeek()), "the song on repeat, and when");
        const QVariantList artists = week.value(QStringLiteral("artists")).toList();
        check(artists.size() == 2 && artists.first().toMap().value(QStringLiteral("artist")).toString() == QLatin1String("B")
                  && artists.last().toMap().value(QStringLiteral("songCount")).toInt() == 2, "artists and how many of their songs");
        check(history.weekOf(first.addDays(-4), at(3, 12)).value(QStringLiteral("newSongs")).toInt() == 0, "the first week has nothing to be new against");
    }
    QSettings().clear();
    std::printf("%d of %d failed\n", failed, checks);
    return failed != 0;
}
