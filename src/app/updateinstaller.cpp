#include "app/updateinstaller.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QProcess>
#include <QSysInfo>
#include <QThread>
#include <QTimer>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif

#include <algorithm>

namespace {

constexpr int kManifestFormat = 1;
constexpr qint64 kMaxManifestBytes = 4 * 1024 * 1024;
#ifdef Q_OS_ANDROID
constexpr const char *kUpdateHelper = "com/nurislamaibekuly/yourlyrics/UpdateHelper";
#endif
constexpr const char *kUserAgent = "yourLyrics (https://github.com/nurislamaibekuly/yourLyrics)";

QString stagingRoot(const QString &root)
{
    // Next to the app, so moving files in and out is a same-volume rename.
    return QFileInfo(root).absolutePath() + QStringLiteral("/.yourLyrics-update");
}

bool safeRelativePath(const QString &path)
{
    if (path.isEmpty() || QDir::isAbsolutePath(path) || path.contains(QLatin1Char('\\')))
        return false;
    const QStringList parts = path.split(QLatin1Char('/'));
    for (const QString &part : parts) {
        if (part.isEmpty() || part == QLatin1String(".") || part == QLatin1String(".."))
            return false;
    }
    return true;
}

// Must match scripts/update-manifest.py: symlinks hash their target text.
QByteArray hashPath(const QString &path)
{
    const QFileInfo info(path);
    QCryptographicHash hash(QCryptographicHash::Sha256);
    if (info.isSymLink()) {
        hash.addData(QByteArrayLiteral("link:") + info.readSymLink().toUtf8());
        return hash.result().toHex();
    }
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return {};
    if (!hash.addData(&file))
        return {};
    return hash.result().toHex();
}

bool matches(const QString &path, const UpdateInstaller::FileEntry &entry)
{
    const QFileInfo info(path);
    if (!entry.link.isEmpty())
        return info.isSymLink() && info.readSymLink() == entry.link;
    if (info.isSymLink() || !info.isFile() || info.size() != entry.size)
        return false;
    return hashPath(path) == entry.sha256;
}

// QFile::rename refuses symlinks whose target doesn't resolve from where
// they sit; framework links are relative, so rename the entry itself.
bool movePath(const QString &from, const QString &to)
{
    return QDir().rename(from, to);
}

bool removePath(const QString &path)
{
    const QFileInfo info(path);
    if (info.isSymLink() || info.isFile())
        return QFile::remove(path);
    if (info.isDir())
        return QDir(path).removeRecursively();
    return true;
}

template <typename Work, typename Done>
void runInBackground(QObject *owner, Work work, Done done)
{
    QPointer<QObject> guard(owner);
    QThread *thread = QThread::create([guard, work, done]() {
        auto result = work();
        QMetaObject::invokeMethod(qApp, [guard, done, result]() {
            if (guard)
                done(result);
        }, Qt::QueuedConnection);
    });
    QObject::connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    thread->start();
}

} // namespace

UpdateInstaller::UpdateInstaller(QObject *parent)
    : QObject(parent)
{
#ifdef Q_OS_ANDROID
    m_packagePoll.setInterval(150);
    connect(&m_packagePoll, &QTimer::timeout, this, [this]() {
        // UpdateHelper: 1 downloading, 2 ready, 3 failed.
        const jint state = QJniObject::callStaticMethod<jint>(kUpdateHelper, "state", "()I");
        if (state == 1) {
            const jlong done = QJniObject::callStaticMethod<jlong>(kUpdateHelper, "done", "()J");
            const double progress = m_downloadBytes > 0 ? std::min(1.0, double(done) / double(m_downloadBytes)) : 0.0;
            if (progress != m_progress) {
                m_progress = progress;
                emit changed();
            }
            return;
        }
        m_packagePoll.stop();
        if (state == 2) {
            m_progress = 1.0;
            setState(State::Ready);
            restartApp();
        } else {
            fail(QJniObject::callStaticObjectMethod(kUpdateHelper, "error", "()Ljava/lang/String;").toString());
        }
    });
#endif
}

QString UpdateInstaller::platformKey()
{
    // The architecture the running binary was built for, not the CPU: an
    // Intel build under Rosetta must keep updating to Intel.
    const QString arch = QSysInfo::buildCpuArchitecture();
#if defined(Q_OS_MACOS)
    if (arch == QLatin1String("arm64"))
        return QStringLiteral("macos-arm64");
    if (arch == QLatin1String("x86_64"))
        return QStringLiteral("macos-x64");
#elif defined(Q_OS_WIN)
    if (arch == QLatin1String("x86_64"))
        return QStringLiteral("windows-x64");
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    if (arch == QLatin1String("x86_64"))
        return QStringLiteral("linux-x64");
#endif
    Q_UNUSED(arch);
    return {};
}

QString UpdateInstaller::installRoot()
{
    const QString appDir = QCoreApplication::applicationDirPath();
#if defined(Q_OS_MACOS)
    const QString bundle = QDir::cleanPath(appDir + QStringLiteral("/../.."));
    return bundle.endsWith(QLatin1String(".app")) ? bundle : QString();
#else
    return appDir;
#endif
}

void UpdateInstaller::cleanupAfterUpdate()
{
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kUpdateHelper, "cleanup", "(Landroid/content/Context;)V",
                                       QNativeInterface::QAndroidApplication::context().object());
    return;
#endif
    const QString root = installRoot();
    if (root.isEmpty() || platformKey().isEmpty())
        return;
    const QString staging = stagingRoot(root);
    if (QFileInfo::exists(staging))
        QDir(staging).removeRecursively();
}

QString UpdateInstaller::blockedReason()
{
    const QString root = installRoot();
    if (platformKey().isEmpty() || root.isEmpty())
        return {};
#if defined(Q_OS_MACOS)
    // macOS runs a downloaded app from a hidden read-only copy until it is moved.
    if (root.contains(QLatin1String("/AppTranslocation/")))
        return QStringLiteral("yourLyrics can't update itself until you move it to your Applications folder. Until then, updates open in your browser.");
#endif
    if (QFileInfo(root).isWritable() && QFileInfo(QFileInfo(root).absolutePath()).isWritable())
        return {};
    return QStringLiteral("yourLyrics can't change the folder it's in, so updates open in your browser. Move it to a folder of your own to update inside the app.");
}

bool UpdateInstaller::supported() const
{
#ifdef Q_OS_ANDROID
    return true;
#endif
    const QString root = installRoot();
    return !platformKey().isEmpty() && !root.isEmpty() && blockedReason().isEmpty();
}

void UpdateInstaller::setState(State state)
{
    m_state = state;
    emit changed();
}

void UpdateInstaller::fail(const QString &message, bool manualDownload)
{
    qWarning().noquote() << "[update]" << message;
    if (m_reply) {
        m_reply->disconnect(this);
        m_reply->abort();
        m_reply->deleteLater();
        m_reply = nullptr;
    }
    delete m_out;
    m_out = nullptr;
    delete m_hash;
    m_hash = nullptr;
    m_error = message;
    m_manualDownload = manualDownload;
    setState(State::Failed);
}

void UpdateInstaller::start(const QUrl &manifestUrl, const QString &version)
{
    if (m_state == State::Preparing || m_state == State::Downloading || m_state == State::Installing)
        return;
    m_manifestUrl = manifestUrl;
    m_version = version;
    m_error.clear();
    m_manualDownload = false;
    m_progress = 0.0;
    m_downloadBytes = 0;
    m_doneBytes = 0;
    m_pending.clear();
    m_index = 0;

    const QString root = installRoot();
    if (!supported() || !manifestUrl.isValid()) {
        fail(QStringLiteral("This copy can't update itself here."), true);
        return;
    }
    // Probe for real: permission bits alone are not reliable on every platform.
    m_workDir = stagingRoot(root) + QLatin1Char('/') + version;
    QDir(m_workDir).removeRecursively();
    QFile probe(root + QStringLiteral("/.yourLyrics-write-test"));
    const bool writable = QDir().mkpath(m_workDir) && probe.open(QIODevice::WriteOnly);
    probe.close();
    probe.remove();
    if (!writable) {
        fail(QStringLiteral("yourLyrics is in a folder it can't write to."), true);
        return;
    }

    setState(State::Preparing);
    QNetworkRequest request(manifestUrl);
    request.setRawHeader("User-Agent", kUserAgent);
    request.setTransferTimeout(15000);
    m_reply = m_nam.get(request);
    QNetworkReply *reply = m_reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (m_reply != reply)
            return;
        m_reply = nullptr;
        if (reply->error() != QNetworkReply::NoError) {
            fail(QStringLiteral("Couldn't download the update list: ") + reply->errorString());
            return;
        }
        onManifest(reply->read(kMaxManifestBytes));
    });
}

void UpdateInstaller::startPackage(const QUrl &url, const QString &version, const QByteArray &sha256, qint64 size)
{
    if (m_state == State::Downloading)
        return;
    m_version = version;
    m_error.clear();
    m_manualDownload = false;
    m_progress = 0.0;
    m_downloadBytes = size;
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(
        kUpdateHelper, "start",
        "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;J)V",
        QNativeInterface::QAndroidApplication::context().object(),
        QJniObject::fromString(url.toString(QUrl::FullyEncoded)).object<jstring>(),
        QJniObject::fromString(version).object<jstring>(),
        QJniObject::fromString(QString::fromLatin1(sha256)).object<jstring>(),
        static_cast<jlong>(size));
    setState(State::Downloading);
    m_packagePoll.start();
#else
    Q_UNUSED(url);
    Q_UNUSED(sha256);
    fail(QStringLiteral("This copy can't update itself here."), true);
#endif
}

void UpdateInstaller::onManifest(const QByteArray &body)
{
    const QJsonObject doc = QJsonDocument::fromJson(body).object();
    if (doc.value(QStringLiteral("format")).toInt() != kManifestFormat
        || doc.value(QStringLiteral("platform")).toString() != platformKey()) {
        fail(QStringLiteral("The update list doesn't match this copy of yourLyrics."), true);
        return;
    }

    QList<Component> components;
    for (const QJsonValue &cv : doc.value(QStringLiteral("components")).toArray()) {
        const QJsonObject co = cv.toObject();
        Component c;
        c.name = co.value(QStringLiteral("name")).toString();
        c.archive = co.value(QStringLiteral("archive")).toString();
        c.sha256 = co.value(QStringLiteral("sha256")).toString().toLatin1();
        c.size = static_cast<qint64>(co.value(QStringLiteral("size")).toDouble());
        if (!safeRelativePath(c.archive) || c.archive.contains(QLatin1Char('/')) || c.sha256.size() != 64) {
            fail(QStringLiteral("The update list is damaged."));
            return;
        }
        for (const QJsonValue &fv : co.value(QStringLiteral("files")).toArray()) {
            const QJsonObject fo = fv.toObject();
            FileEntry f;
            f.path = fo.value(QStringLiteral("path")).toString();
            f.sha256 = fo.value(QStringLiteral("sha256")).toString().toLatin1();
            f.size = static_cast<qint64>(fo.value(QStringLiteral("size")).toDouble());
            f.link = fo.value(QStringLiteral("link")).toString();
            if (!safeRelativePath(f.path)) {
                fail(QStringLiteral("The update list is damaged."));
                return;
            }
            c.files.append(f);
        }
        components.append(c);
    }
    if (components.isEmpty()) {
        fail(QStringLiteral("The update list is empty."));
        return;
    }

    // Hashing the installed app takes a moment; keep the UI responsive.
    const QString root = installRoot();
    runInBackground(this, [root, components]() {
        QList<Component> changed;
        for (const Component &c : components) {
            for (const FileEntry &f : c.files) {
                if (!matches(root + QLatin1Char('/') + f.path, f)) {
                    changed.append(c);
                    break;
                }
            }
        }
        return changed;
    }, [this](const QList<Component> &changed) {
        m_pending = changed;
        if (m_pending.isEmpty()) {
            // Every file already matches the new release.
            setState(State::Ready);
            return;
        }
        for (const Component &c : m_pending)
            m_downloadBytes += c.size;
        qInfo().noquote() << "[update] downloading" << m_pending.size() << "component(s)," << m_downloadBytes << "bytes";
        m_index = 0;
        setState(State::Downloading);
        downloadNext();
    });
}

void UpdateInstaller::downloadNext()
{
    if (m_index >= m_pending.size()) {
        m_index = 0;
        setState(State::Installing);
        extractNext();
        return;
    }
    const Component &c = m_pending.at(m_index);
    QDir().mkpath(m_workDir + QStringLiteral("/dl"));
    m_out = new QFile(m_workDir + QStringLiteral("/dl/") + c.archive);
    if (!m_out->open(QIODevice::WriteOnly)) {
        fail(QStringLiteral("Couldn't save the update: ") + m_out->errorString());
        return;
    }
    m_hash = new QCryptographicHash(QCryptographicHash::Sha256);

    QNetworkRequest request(m_manifestUrl.resolved(QUrl(c.archive)));
    request.setRawHeader("User-Agent", kUserAgent);
    request.setTransferTimeout(30000);
    m_reply = m_nam.get(request);
    QNetworkReply *reply = m_reply;
    connect(reply, &QIODevice::readyRead, this, [this, reply]() {
        const QByteArray chunk = reply->readAll();
        m_hash->addData(chunk);
        if (m_out->write(chunk) != chunk.size()) {
            fail(QStringLiteral("Couldn't save the update: ") + m_out->errorString());
            return;
        }
        m_doneBytes += chunk.size();
        if (m_downloadBytes > 0)
            m_progress = std::min(1.0, double(m_doneBytes) / double(m_downloadBytes));
        emit changed();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply]() {
        reply->deleteLater();
        if (m_reply != reply)
            return;
        m_reply = nullptr;
        if (reply->error() != QNetworkReply::NoError) {
            fail(QStringLiteral("The download failed: ") + reply->errorString());
            return;
        }
        const QByteArray tail = reply->readAll();
        m_hash->addData(tail);
        m_out->write(tail);
        m_out->close();
        const Component &c = m_pending.at(m_index);
        const bool ok = m_hash->result().toHex() == c.sha256 && m_out->size() == c.size;
        delete m_out;
        m_out = nullptr;
        delete m_hash;
        m_hash = nullptr;
        if (!ok) {
            fail(QStringLiteral("The download was damaged. Try again."));
            return;
        }
        ++m_index;
        downloadNext();
    });
}

void UpdateInstaller::extractNext()
{
    if (m_index >= m_pending.size()) {
        installStaged();
        return;
    }
    const QString archive = m_workDir + QStringLiteral("/dl/") + m_pending.at(m_index).archive;
    const QString target = m_workDir + QStringLiteral("/new");
    QDir().mkpath(target);
#if defined(Q_OS_WIN)
    const QString tar = qEnvironmentVariable("SystemRoot", QStringLiteral("C:\\Windows")) + QStringLiteral("\\System32\\tar.exe");
#else
    const QString tar = QFile::exists(QStringLiteral("/usr/bin/tar")) ? QStringLiteral("/usr/bin/tar") : QStringLiteral("tar");
#endif
    auto *process = new QProcess(this);
    connect(process, &QProcess::finished, this, [this, process](int code, QProcess::ExitStatus status) {
        const QString err = QString::fromLocal8Bit(process->readAllStandardError()).trimmed();
        process->deleteLater();
        if (status != QProcess::NormalExit || code != 0) {
            fail(QStringLiteral("Couldn't unpack the update. ") + err);
            return;
        }
        ++m_index;
        extractNext();
    });
    connect(process, &QProcess::errorOccurred, this, [this, process](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart)
            return;
        process->deleteLater();
        fail(QStringLiteral("Couldn't run tar to unpack the update."), true);
    });
    process->start(tar, {QStringLiteral("-xzf"), QDir::toNativeSeparators(archive),
                         QStringLiteral("-C"), QDir::toNativeSeparators(target)});
}

void UpdateInstaller::installStaged()
{
    const QString root = installRoot();
    const QString work = m_workDir;
    const QList<Component> components = m_pending;

    runInBackground(this, [root, work, components]() -> QString {
        const QString fresh = work + QStringLiteral("/new/");
        const QString old = work + QStringLiteral("/old/");

        // Check every unpacked file before touching the installed app.
        for (const Component &c : components) {
            for (const FileEntry &f : c.files) {
                if (!matches(fresh + f.path, f))
                    return QStringLiteral("The unpacked update doesn't match (%1).").arg(f.path);
            }
        }

        // Swap file by file. Running executables and loaded libraries can be
        // moved (even on Windows), so the old copies go to the staging folder
        // and are deleted on the next launch. Any failure rolls back.
        struct Swap { QString target; QString backup; bool hadOld; };
        QList<Swap> done;
        auto rollback = [&done]() {
            for (auto it = done.crbegin(); it != done.crend(); ++it) {
                removePath(it->target);
                if (it->hadOld)
                    movePath(it->backup, it->target);
            }
        };
        for (const Component &c : components) {
            for (const FileEntry &f : c.files) {
                const QString target = root + QLatin1Char('/') + f.path;
                const QString backup = old + f.path;
                const QFileInfo existing(target);
                if (matches(target, f))
                    continue;
                QDir().mkpath(QFileInfo(target).absolutePath());
                Swap swap { target, backup, existing.exists() || existing.isSymLink() };
                if (swap.hadOld) {
                    QDir().mkpath(QFileInfo(backup).absolutePath());
                    removePath(backup);
                    if (!movePath(target, backup)) {
                        rollback();
                        return QStringLiteral("Couldn't move %1 out of the way.").arg(f.path);
                    }
                }
                done.append(swap);
                if (!movePath(fresh + f.path, target)) {
                    rollback();
                    return QStringLiteral("Couldn't put %1 in place.").arg(f.path);
                }
            }
        }
        QDir(work + QStringLiteral("/dl")).removeRecursively();
        QDir(work + QStringLiteral("/new")).removeRecursively();
        return {};
    }, [this](const QString &error) {
        if (!error.isEmpty()) {
            fail(error);
            return;
        }
        m_progress = 1.0;
        qInfo().noquote() << "[update] installed" << m_version << "- restart to finish";
        setState(State::Ready);
    });
}

void UpdateInstaller::restartApp()
{
#ifdef Q_OS_ANDROID
    // Android closes the app itself once the person has agreed to the update.
    const bool opened = QJniObject::callStaticMethod<jboolean>(
        kUpdateHelper, "install", "(Landroid/content/Context;Ljava/lang/String;)Z",
        QNativeInterface::QAndroidApplication::context().object(),
        QJniObject::fromString(m_version).object<jstring>());
    if (!opened)
        fail(QStringLiteral("Couldn't open Android's installer. Download the update in your browser instead."), true);
    return;
#endif
    const QString root = installRoot();
    bool started = false;
#if defined(Q_OS_MACOS)
    started = QProcess::startDetached(QStringLiteral("/usr/bin/open"), {QStringLiteral("-n"), root});
#elif defined(Q_OS_WIN)
    started = QProcess::startDetached(root + QStringLiteral("/yourLyrics.exe"), {}, root);
#else
    started = QProcess::startDetached(root + QStringLiteral("/yourLyrics"), {}, root);
#endif
    if (!started) {
        fail(QStringLiteral("Couldn't restart yourLyrics. Quit and open it again to finish."));
        return;
    }
    QTimer::singleShot(150, qApp, &QCoreApplication::quit);
}
