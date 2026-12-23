#include "songfiles.h"

#include "artworkprovider.h"
#include "lyrics/lyricsparser.h"
#include "lyrics/lyricsprovider.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QImage>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThread>
#include <QTimer>
#if QT_CONFIG(process)
#include <QProcess>
#endif
#ifdef HAVE_QT_MULTIMEDIA
#include <QMediaPlayer>
#endif
#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QtCore/private/qandroidextras_p.h>
#endif

#include <algorithm>
#include <memory>

namespace {

const QString kLyrics = QStringLiteral("lyrics");
const QString kArtwork = QStringLiteral("artwork");
const QString kAnimated = QStringLiteral("animated");
const QString kShownTitle = QStringLiteral("shownTitle");
const QString kShownArtist = QStringLiteral("shownArtist");

constexpr qint64 kMaxLyricsBytes = 4LL * 1024 * 1024;
constexpr qint64 kMaxArtworkBytes = 64LL * 1024 * 1024;
constexpr qint64 kMaxAnimatedBytes = 300LL * 1024 * 1024;
constexpr int kArtworkSide = 2048;

QString identity(const QString &title, const QString &artist)
{
    return title.trimmed().toLower() + QLatin1Char('\x1f') + artist.trimmed().toLower();
}

QString storage()
{
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // The app itself is installed as yourLyrics/yourLyrics there, where Qt would put its data.
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/yourLyrics-songs");
#else
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation)
        + QStringLiteral("/songs");
#endif
}

QString folder(const QString &title, const QString &artist)
{
    return storage() + QLatin1Char('/')
        + QString::fromLatin1(QCryptographicHash::hash(identity(title, artist).toUtf8(),
                                                       QCryptographicHash::Sha1).toHex());
}

// Only used from the main thread.
QHash<QString, QJsonObject> &known()
{
    static QHash<QString, QJsonObject> songs;
    return songs;
}

QJsonObject readSong(const QString &dir)
{
    const auto it = known().constFind(dir);
    if (it != known().constEnd())
        return *it;
    QJsonObject song;
    QFile file(dir + QStringLiteral("/song.json"));
    if (file.open(QIODevice::ReadOnly))
        song = QJsonDocument::fromJson(file.readAll()).object();
    known().insert(dir, song);
    return song;
}

bool writeSong(const QString &dir, const QJsonObject &song)
{
    known().insert(dir, song);
    QSaveFile file(dir + QStringLiteral("/song.json"));
    return file.open(QIODevice::WriteOnly) && file.write(QJsonDocument(song).toJson()) > 0 && file.commit();
}

// Removes files this song no longer uses. A little later, because Windows
// can't delete a video that is still being let go of.
void sweepLater(QObject *context, const QString &dir)
{
    QTimer::singleShot(3000, context, [dir]() {
        const QJsonObject song = readSong(dir);
        QStringList keep;
        for (const QString &kind : {kLyrics, kArtwork, kAnimated})
            keep.append(song.value(kind).toObject().value(QStringLiteral("file")).toString());
        bool used = false;
        QDir folder(dir);
        for (const QString &name : folder.entryList(QDir::Files)) {
            if (keep.contains(name))
                used = true;
            else if (name.startsWith(QLatin1String("file-")))
                folder.remove(name);
        }
        if (!used && !song.contains(kLyrics) && !song.contains(kArtwork) && !song.contains(kAnimated)
            && !song.contains(kShownTitle) && !song.contains(kShownArtist)) {
            folder.remove(QStringLiteral("song.json"));
            QDir().rmdir(dir); // stays if something is still in there
        }
    });
}

bool isAnimatedImage(const QString &suffix)
{
    return suffix == QLatin1String("gif") || suffix == QLatin1String("webp");
}

struct Import {
    QString file; // name inside the song's folder
    QString error;
};

// Copies the file, turning a cover into a plain square image. Runs on its own thread.
Import importFile(const QString &kind, const QString &source, const QString &suffix,
                  const QString &displayName, const QString &dir)
{
    const QString unreadable = QStringLiteral("That file couldn't be opened.");
    const QString unsaved = QStringLiteral("It couldn't be saved. Check that there is enough free space.");
    const qint64 limit = kind == kLyrics ? kMaxLyricsBytes : kind == kArtwork ? kMaxArtworkBytes : kMaxAnimatedBytes;
    QFile in(source);
    if (!in.open(QIODevice::ReadOnly))
        return {{}, unreadable};
    if (in.size() > limit)
        return {{}, QStringLiteral("That file is too big. The limit is %1 MB.").arg(limit / 1024 / 1024)};
    if (!QDir().mkpath(dir))
        return {{}, unsaved};

    // A new name each time: a player or a cached picture may still hold the old one.
    const QString base = QStringLiteral("file-%1-%2").arg(kind).arg(QDateTime::currentMSecsSinceEpoch());

    if (kind == kArtwork) {
        const QByteArray bytes = in.readAll();
        QImage image = ArtworkImageProvider::decode(bytes);
        if (image.isNull())
            return {{}, QStringLiteral("yourLyrics can't read that picture. Try a PNG or JPEG.")};
        const int side = std::min(image.width(), image.height());
        image = image.copy((image.width() - side) / 2, (image.height() - side) / 2, side, side);
        if (side > kArtworkSide)
            image = image.scaled(kArtworkSide, kArtworkSide, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        const bool lossless = suffix == QLatin1String("png");
        const QString name = base + (lossless ? QStringLiteral(".png") : QStringLiteral(".jpg"));
        QSaveFile out(dir + QLatin1Char('/') + name);
        if (!out.open(QIODevice::WriteOnly) || !image.save(&out, lossless ? "PNG" : "JPEG", lossless ? -1 : 95)
            || !out.commit())
            return {{}, unsaved};
        return {name, {}};
    }

    if (kind == kLyrics) {
        const QString text = QString::fromUtf8(in.readAll());
        if (LyricsParser::parseLyrics(text, displayName).isEmpty())
            return {{}, QStringLiteral("There are no lyrics yourLyrics can read in that file. It opens TTML, LRC and QRC.")};
        in.seek(0);
    }

    const QString name = base + QLatin1Char('.') + suffix;
    QSaveFile out(dir + QLatin1Char('/') + name);
    if (!out.open(QIODevice::WriteOnly))
        return {{}, unsaved};
    qint64 total = 0;
    while (true) {
        const QByteArray chunk = in.read(1 << 20);
        if (chunk.isEmpty())
            break;
        total += chunk.size();
        if (total > limit || out.write(chunk) != chunk.size())
            return {{}, unsaved};
    }
    if (in.error() != QFileDevice::NoError || total == 0)
        return {{}, unreadable};
    if (!out.commit())
        return {{}, unsaved};

    if (kind == kAnimated && isAnimatedImage(suffix)) {
        QImageReader reader(dir + QLatin1Char('/') + name);
        if (reader.read().isNull()) {
            QFile::remove(dir + QLatin1Char('/') + name);
            return {{}, QStringLiteral("yourLyrics can't play that file. Try an MP4 or GIF.")};
        }
    }
    return {name, {}};
}

} // namespace

SongFiles::SongFiles(QObject *parent)
    : QObject(parent)
{
}

QString SongFiles::path(const QString &kind, const QString &title, const QString &artist)
{
    if (title.trimmed().isEmpty())
        return {};
    const QString dir = folder(title, artist);
    const QString file = readSong(dir).value(kind).toObject().value(QStringLiteral("file")).toString();
    if (file.isEmpty())
        return {};
    const QString full = dir + QLatin1Char('/') + file;
    return QFileInfo::exists(full) ? full : QString();
}

QString SongFiles::name(const QString &kind, const QString &title, const QString &artist)
{
    if (path(kind, title, artist).isEmpty())
        return {};
    return readSong(folder(title, artist)).value(kind).toObject().value(QStringLiteral("name")).toString();
}

bool SongFiles::sameSong(const QString &title, const QString &artist,
                         const QString &otherTitle, const QString &otherArtist)
{
    return identity(title, artist) == identity(otherTitle, otherArtist);
}

void SongFiles::add(const QString &kind, const QUrl &url, const QString &title, const QString &artist)
{
    if (title.trimmed().isEmpty() || (kind != kLyrics && kind != kArtwork && kind != kAnimated))
        return;
    // Android hands out content:// addresses, which QFile opens as they are.
    const QString source = url.isLocalFile() ? url.toLocalFile() : url.toString();
    QString name = QFileInfo(source).fileName();
    if (name.isEmpty())
        name = QStringLiteral("File");
    QString suffix = QFileInfo(name).suffix().toLower();
    if (suffix.isEmpty() || suffix.size() > 5)
        suffix = kind == kAnimated ? QStringLiteral("mp4") : QStringLiteral("bin");
    const QString dir = folder(title, artist);

    QPointer<SongFiles> self(this);
    auto result = std::make_shared<Import>();
    QThread *thread = QThread::create([=]() { *result = importFile(kind, source, suffix, name, dir); });
    connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    connect(thread, &QThread::finished, this, [=, this]() {
        if (!self)
            return;
        if (!result->error.isEmpty()) {
            qWarning().noquote() << "[song-files]" << kind << result->error;
            sweepLater(this, dir);
            emit failed(result->error);
        } else if (kind == kAnimated && !isAnimatedImage(suffix)) {
            checkVideo(kind, result->file, name, title, artist);
        } else {
            commit(kind, result->file, name, title, artist);
        }
    });
    thread->start();
}

// Only keeps a video this computer can play.
void SongFiles::checkVideo(const QString &kind, const QString &file, const QString &name,
                           const QString &title, const QString &artist)
{
    const QString dir = folder(title, artist);
    auto reject = [this, dir]() {
        sweepLater(this, dir);
        emit failed(QStringLiteral("yourLyrics can't play that file. Try an MP4 or GIF."));
    };
#ifdef HAVE_QT_MULTIMEDIA
    // Without anywhere to draw, but opening it is enough to know what is inside.
    auto *player = new QMediaPlayer(this);
    auto done = std::make_shared<bool>(false);
    auto finish = [=, this](bool works) {
        if (std::exchange(*done, true))
            return;
        player->stop();
        player->deleteLater();
        if (works)
            commit(kind, file, name, title, artist);
        else
            reject();
    };
    connect(player, &QMediaPlayer::hasVideoChanged, this, [finish](bool hasVideo) {
        if (hasVideo)
            finish(true);
    }, Qt::QueuedConnection);
    connect(player, &QMediaPlayer::mediaStatusChanged, this, [=](QMediaPlayer::MediaStatus status) {
        if (status == QMediaPlayer::InvalidMedia)
            finish(false);
        else if (status == QMediaPlayer::LoadedMedia)
            QTimer::singleShot(500, player, [=]() { finish(player->hasVideo()); });
    }, Qt::QueuedConnection);
    connect(player, &QMediaPlayer::errorOccurred, this, [finish](QMediaPlayer::Error, const QString &message) {
        qWarning().noquote() << "[song-files]" << message;
        finish(false);
    }, Qt::QueuedConnection);
    QTimer::singleShot(10000, player, [finish]() { finish(false); });
    player->setSource(QUrl::fromLocalFile(dir + QLatin1Char('/') + file));
#else
    Q_UNUSED(kind);
    Q_UNUSED(file);
    Q_UNUSED(name);
    reject();
#endif
}

void SongFiles::commit(const QString &kind, const QString &file, const QString &name,
                       const QString &title, const QString &artist)
{
    const QString dir = folder(title, artist);
    QJsonObject song = readSong(dir);
    song.insert(QStringLiteral("title"), title.trimmed());
    song.insert(QStringLiteral("artist"), artist.trimmed());
    song.insert(kind, QJsonObject{{QStringLiteral("file"), file}, {QStringLiteral("name"), name}});
    if (!writeSong(dir, song)) {
        known().remove(dir);
        sweepLater(this, dir);
        emit failed(QStringLiteral("It couldn't be saved. Check that there is enough free space."));
        return;
    }
    if (kind == kLyrics)
        LyricsProvider::setTrackOverride(title, artist, QString::fromLatin1(lyricsSourceId), {}, {});
    qInfo().noquote() << "[song-files] saved" << kind;
    sweepLater(this, dir);
    announce(kind, title, artist);
}

void SongFiles::remove(const QString &kind, const QString &title, const QString &artist)
{
    const QString dir = folder(title, artist);
    QJsonObject song = readSong(dir);
    if (!song.contains(kind))
        return;
    song.remove(kind);
    writeSong(dir, song);
    if (kind == kLyrics
        && LyricsProvider::trackOverride(title, artist).value(QStringLiteral("source")).toString()
            == QLatin1String(lyricsSourceId))
        LyricsProvider::setTrackOverride(title, artist, {}, {}, {});
    sweepLater(this, dir);
    announce(kind, title, artist);
}

QString SongFiles::shownTitle(const QString &title, const QString &artist) const
{
    return readSong(folder(title, artist)).value(kShownTitle).toString(title);
}

QString SongFiles::shownArtist(const QString &title, const QString &artist) const
{
    return readSong(folder(title, artist)).value(kShownArtist).toString(artist);
}

void SongFiles::setShownNames(const QString &shownTitle, const QString &shownArtist,
                              const QString &title, const QString &artist)
{
    if (title.trimmed().isEmpty())
        return;
    const QString dir = folder(title, artist);
    const QJsonObject before = readSong(dir);
    QJsonObject song = before;
    const auto set = [&song](const QString &key, const QString &value, const QString &original) {
        const QString name = value.simplified();
        if (name.isEmpty() || name == original.simplified())
            song.remove(key);
        else
            song.insert(key, name);
    };
    set(kShownTitle, shownTitle, title);
    set(kShownArtist, shownArtist, artist);
    if (song == before)
        return;
    song.insert(QStringLiteral("title"), title);
    song.insert(QStringLiteral("artist"), artist);
    if (!QDir().mkpath(dir) || !writeSong(dir, song))
        qWarning() << "[song-files] couldn't save the title and artist";
    sweepLater(this, dir);
    ++m_namesRevision;
    emit namesRevisionChanged();
}

void SongFiles::announce(const QString &kind, const QString &title, const QString &artist)
{
    ++m_revision;
    emit revisionChanged();
    emit changed(kind, title, artist);
}

void SongFiles::pick(const QString &kind, const QString &title, const QString &artist)
{
    const QString prompt = kind == kLyrics ? QStringLiteral("Open Lyrics File")
        : kind == kArtwork ? QStringLiteral("Choose Artwork") : QStringLiteral("Choose Animated Artwork");
    const QStringList types = kind == kLyrics
        ? QStringList{QStringLiteral("ttml"), QStringLiteral("xml"), QStringLiteral("lrc"), QStringLiteral("qrc")}
        : kind == kArtwork
        ? QStringList{QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("webp"),
#ifdef Q_OS_MACOS
                      QStringLiteral("heic"), QStringLiteral("tiff"),
#endif
                      QStringLiteral("bmp")}
        : QStringList{QStringLiteral("mp4"), QStringLiteral("m4v"), QStringLiteral("mov"), QStringLiteral("webm"),
                      QStringLiteral("mkv"), QStringLiteral("gif"), QStringLiteral("webp")};

#ifdef Q_OS_ANDROID
    Q_UNUSED(prompt);
    Q_UNUSED(types);
    QJniObject intent("android/content/Intent", "(Ljava/lang/String;)V",
                      QJniObject::fromString(QStringLiteral("android.intent.action.OPEN_DOCUMENT")).object<jstring>());
    intent.callObjectMethod("addCategory", "(Ljava/lang/String;)Landroid/content/Intent;",
                            QJniObject::fromString(QStringLiteral("android.intent.category.OPENABLE")).object<jstring>());
    // One type only: lyrics files have none of their own, and a GIF is a picture.
    intent.callObjectMethod("setType", "(Ljava/lang/String;)Landroid/content/Intent;",
                            QJniObject::fromString(kind == kArtwork ? QStringLiteral("image/*")
                                                                    : QStringLiteral("*/*")).object<jstring>());
    QPointer<SongFiles> self(this);
    QtAndroidPrivate::startActivity(intent, 0x5F11, [=](int, int resultCode, const QJniObject &data) {
        constexpr int resultOk = -1;
        if (resultCode != resultOk || !data.isValid())
            return;
        const QJniObject uri = data.callObjectMethod("getData", "()Landroid/net/Uri;");
        if (!uri.isValid())
            return;
        const QUrl url(uri.toString());
        QMetaObject::invokeMethod(qApp, [=]() {
            if (self)
                self->add(kind, url, title, artist);
        }, Qt::QueuedConnection);
    });
#elif QT_CONFIG(process)
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [=, this](int code, QProcess::ExitStatus status) {
        QString path = QString::fromUtf8(process->readAllStandardOutput());
        while (path.endsWith(QLatin1Char('\n')) || path.endsWith(QLatin1Char('\r')))
            path.chop(1);
        process->deleteLater();
        if (status == QProcess::NormalExit && code == 0 && !path.isEmpty())
            add(kind, QUrl::fromLocalFile(path), title, artist);
    });
#if defined(Q_OS_MACOS)
    // Lyrics files have no type the system knows, so any file can be chosen there.
    const QString filter = kind == kLyrics ? QString()
        : QStringLiteral(" of type {\"%1\"}").arg(types.join(QStringLiteral("\", \"")));
    process->start(QStringLiteral("/usr/bin/osascript"), {
        QStringLiteral("-e"),
        QStringLiteral("POSIX path of (choose file with prompt \"%1\"%2)").arg(prompt, filter),
    });
#elif defined(Q_OS_WIN)
    const QString patterns = QStringLiteral("*.") + types.join(QStringLiteral(";*."));
    process->start(QStringLiteral("powershell"), {
        QStringLiteral("-NoProfile"), QStringLiteral("-STA"), QStringLiteral("-Command"),
        QStringLiteral("[Console]::OutputEncoding=New-Object System.Text.UTF8Encoding $false;"
                       "Add-Type -AssemblyName System.Windows.Forms;"
                       "$d=New-Object System.Windows.Forms.OpenFileDialog;"
                       "$d.Title='%1';"
                       "$d.Filter='Supported files|%2|All files (*.*)|*.*';"
                       "if($d.ShowDialog() -eq 'OK'){Write-Output $d.FileName}").arg(prompt, patterns),
    });
#else
    const QString patterns = QStringLiteral("*.") + types.join(QStringLiteral(" *."));
    connect(process, &QProcess::errorOccurred, this, [=, this](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        if (process->program() == QLatin1String("zenity")) {
            QTimer::singleShot(0, process, [=]() {
                process->start(QStringLiteral("kdialog"), {
                    QStringLiteral("--title"), prompt, QStringLiteral("--getopenfilename"), QDir::homePath(),
                    QStringLiteral("%1 (%2)").arg(prompt, patterns),
                });
            });
            return;
        }
        process->deleteLater();
        emit failed(QStringLiteral("Install zenity or kdialog to choose files."));
    });
    process->start(QStringLiteral("zenity"), {
        QStringLiteral("--file-selection"),
        QStringLiteral("--title=") + prompt,
        QStringLiteral("--file-filter=Supported files | ") + patterns,
        QStringLiteral("--file-filter=All files | *"),
    });
#endif
#endif
}
