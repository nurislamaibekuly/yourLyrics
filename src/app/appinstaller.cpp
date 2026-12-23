#include "appinstaller.h"

#include "updateinstaller.h"
#include "media/singmodel.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QPointer>
#include <QProcess>
#include <QSaveFile>
#include <QSettings>
#include <QStandardPaths>
#include <QThread>
#include <QDebug>

#ifdef Q_OS_UNIX
#include <unistd.h>
#endif

namespace {

constexpr auto kSkippedKey = "installer/skippedLocations";

#if defined(Q_OS_WIN)
constexpr auto kUninstallKey =
    "HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\yourLyrics";
#endif

bool isDesktop()
{
#if defined(Q_OS_MACOS) || defined(Q_OS_WIN) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))
    return true;
#else
    return false;
#endif
}

QString canonical(const QString &path)
{
    const QString c = QFileInfo(path).canonicalFilePath();
    return c.isEmpty() ? QDir::cleanPath(path) : c;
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

qint64 treeSize(const QString &root)
{
    qint64 total = 0;
    QDirIterator it(root, QDir::Files | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot,
                    QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        if (!it.fileInfo().isSymLink())
            total += it.fileInfo().size();
    }
    return total;
}

// Copies a whole app folder. Symlinks are recreated as links (a macOS bundle's
// frameworks depend on them), files keep their permissions.
QString copyTree(const QString &from, const QString &to, std::atomic<qint64> &copied)
{
    if (!QDir().mkpath(to))
        return QStringLiteral("Couldn't create %1").arg(QDir::toNativeSeparators(to));
    const QDir source(from);
    QDirIterator it(from, QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot,
                    QDirIterator::Subdirectories);
    while (it.hasNext()) {
        const QString path = it.next();
        const QFileInfo info = it.fileInfo();
        const QString dest = to + QLatin1Char('/') + source.relativeFilePath(path);
        if (info.isSymLink()) {
#ifdef Q_OS_UNIX
            QDir().mkpath(QFileInfo(dest).absolutePath());
            const QByteArray target = QFile::encodeName(info.readSymLink());
            if (::symlink(target.constData(), QFile::encodeName(dest).constData()) != 0)
                return QStringLiteral("Couldn't copy %1").arg(info.fileName());
#endif
            continue;
        }
        if (info.isDir()) {
            if (!QDir().mkpath(dest))
                return QStringLiteral("Couldn't create %1").arg(QDir::toNativeSeparators(dest));
            continue;
        }
        QDir().mkpath(QFileInfo(dest).absolutePath());
        if (!QFile::copy(path, dest))
            return QStringLiteral("Couldn't copy %1").arg(info.fileName());
        copied += info.size();
    }
    return {};
}

QString homeDisplay(const QString &path)
{
    const QString home = QDir::homePath();
    QString shown = path;
    if (shown.startsWith(home + QLatin1Char('/')))
        shown = QStringLiteral("~") + shown.mid(home.size());
    return QDir::toNativeSeparators(shown);
}

#if defined(Q_OS_WIN)
QString startMenuShortcut()
{
    return QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation)
        + QStringLiteral("/yourLyrics.lnk");
}

QString desktopShortcutPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::DesktopLocation)
        + QStringLiteral("/yourLyrics.lnk");
}
#endif

#if defined(Q_OS_LINUX)
QString dataHome()
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation);
}
#endif

// Shortcuts, menu entries and uninstall registration for a finished copy.
QString integrate(const QString &root, const QString &exe, bool desktopShortcut)
{
#if defined(Q_OS_MACOS)
    Q_UNUSED(exe);
    Q_UNUSED(desktopShortcut);
    // The copy came from a download: drop the quarantine flag so the
    // installed app opens without asking again.
    QProcess::execute(QStringLiteral("/usr/bin/xattr"),
                      {QStringLiteral("-dr"), QStringLiteral("com.apple.quarantine"), root});
    return {};
#elif defined(Q_OS_WIN)
    const QString menu = startMenuShortcut();
    QDir().mkpath(QFileInfo(menu).absolutePath());
    QFile::remove(menu);
    if (!QFile::link(exe, menu))
        return QStringLiteral("Couldn't add yourLyrics to the Start menu.");
    const QString desktop = desktopShortcutPath();
    QFile::remove(desktop);
    if (desktopShortcut)
        QFile::link(exe, desktop);

    QSettings reg(QString::fromLatin1(kUninstallKey), QSettings::NativeFormat);
    const QString nativeExe = QDir::toNativeSeparators(exe);
    reg.setValue(QStringLiteral("DisplayName"), QStringLiteral("yourLyrics"));
    reg.setValue(QStringLiteral("DisplayVersion"), QCoreApplication::applicationVersion());
    reg.setValue(QStringLiteral("Publisher"), QStringLiteral("yourLyrics"));
    reg.setValue(QStringLiteral("DisplayIcon"), nativeExe);
    reg.setValue(QStringLiteral("InstallLocation"), QDir::toNativeSeparators(root));
    reg.setValue(QStringLiteral("UninstallString"),
                 QStringLiteral("\"%1\" --uninstall").arg(nativeExe));
    reg.setValue(QStringLiteral("NoModify"), 1);
    reg.setValue(QStringLiteral("NoRepair"), 1);
    reg.setValue(QStringLiteral("EstimatedSize"), static_cast<int>(treeSize(root) / 1024));
    reg.sync();
    return {};
#elif defined(Q_OS_LINUX)
    Q_UNUSED(desktopShortcut);
    const QString data = dataHome();
    const QString iconDir = data + QStringLiteral("/icons/hicolor/256x256/apps");
    QDir().mkpath(iconDir);
    const QImage icon = QImage(QStringLiteral(":/shared/icon.png"))
        .scaled(256, 256, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    icon.save(iconDir + QStringLiteral("/yourlyrics.png"));
    // Also keep a copy inside the install and point the entry at it by
    // absolute path, so menus and docks show it without an icon cache refresh.
    const QString iconPath = root + QStringLiteral("/yourlyrics.png");
    icon.save(iconPath);

    const QString appsDir = data + QStringLiteral("/applications");
    QDir().mkpath(appsDir);
    QSaveFile entry(appsDir + QStringLiteral("/yourlyrics.desktop"));
    if (!entry.open(QIODevice::WriteOnly | QIODevice::Text))
        return QStringLiteral("Couldn't add yourLyrics to the app menu.");
    const QString text = QStringLiteral(
        "[Desktop Entry]\n"
        "Type=Application\n"
        "Name=yourLyrics\n"
        "Comment=Word-synced lyrics for whatever is playing\n"
        "Exec=\"%1\"\n"
        "Path=%2\n"
        "Icon=%3\n"
        "Terminal=false\n"
        "Categories=AudioVideo;Audio;Music;\n"
        "StartupWMClass=yourLyrics\n").arg(exe, root, iconPath);
    entry.write(text.toUtf8());
    if (!entry.commit())
        return QStringLiteral("Couldn't add yourLyrics to the app menu.");
    QFile::setPermissions(appsDir + QStringLiteral("/yourlyrics.desktop"),
                          QFile::ReadOwner | QFile::WriteOwner | QFile::ExeOwner
                              | QFile::ReadGroup | QFile::ReadOther);
    return {};
#else
    Q_UNUSED(root);
    Q_UNUSED(exe);
    Q_UNUSED(desktopShortcut);
    return {};
#endif
}

template <typename Work, typename Done>
void runInBackground(QObject *owner, Work work, Done done)
{
    QPointer<QObject> guard(owner);
    QThread *thread = QThread::create([guard, work, done]() {
        const QString result = work();
        QMetaObject::invokeMethod(qApp, [guard, done, result]() {
            if (guard)
                done(result);
        }, Qt::QueuedConnection);
    });
    QObject::connect(thread, &QThread::finished, thread, &QObject::deleteLater);
    thread->start();
}

} // namespace

bool AppInstaller::wantsUninstall(const QStringList &arguments)
{
    return isDesktop() && arguments.contains(QStringLiteral("--uninstall"));
}

bool AppInstaller::shouldOfferInstall(const QStringList &arguments)
{
    if (!isDesktop())
        return false;
    const bool forced = qEnvironmentVariableIsSet("YOURLYRICS_SHOW_INSTALLER");
    if (!forced && (arguments.contains(QStringLiteral("--no-install"))
                    || qEnvironmentVariableIsSet("YOURLYRICS_NO_INSTALL")))
        return false;

    const QString source = sourceRoot();
    const QString target = targetRoot();
    if (source.isEmpty() || target.isEmpty())
        return false;
    const QString here = canonical(source);
    if (here == canonical(target))
        return false;
    if (forced)
        return true;

    // A build tree is a developer running their own build.
    const QString parent = QFileInfo(here).absolutePath();
    if (QFileInfo::exists(here + QStringLiteral("/CMakeCache.txt"))
        || QFileInfo::exists(parent + QStringLiteral("/CMakeCache.txt")))
        return false;
#if defined(Q_OS_MACOS)
    // Already living in an Applications folder, just under another name.
    if (parent == QStringLiteral("/Applications")
        || parent == canonical(QDir::homePath() + QStringLiteral("/Applications")))
        return false;
#endif
    const QStringList skipped = QSettings().value(QString::fromLatin1(kSkippedKey)).toStringList();
    return !skipped.contains(here);
}

AppInstaller::AppInstaller(bool uninstall, QObject *parent)
    : QObject(parent)
    , m_uninstall(uninstall)
    , m_copied(std::make_shared<std::atomic<qint64>>(0))
{
    m_progressTimer.setInterval(50);
    connect(&m_progressTimer, &QTimer::timeout, this, [this]() {
        if (m_total > 0) {
            m_progress = qBound(0.0, double(m_copied->load()) / double(m_total), 1.0);
            emit changed();
        }
    });
}

AppInstaller::~AppInstaller() = default;

QString AppInstaller::sourceRoot()
{
    return UpdateInstaller::installRoot();
}

QString AppInstaller::targetRoot()
{
    // For testing the installer without touching the real install.
    const QString overridden = qEnvironmentVariable("YOURLYRICS_INSTALL_TARGET");
    if (!overridden.isEmpty())
        return QDir::cleanPath(QDir::fromNativeSeparators(overridden));
#if defined(Q_OS_MACOS)
    const QString system = QStringLiteral("/Applications");
    if (QFileInfo(system).isWritable())
        return system + QStringLiteral("/yourLyrics.app");
    return QDir::homePath() + QStringLiteral("/Applications/yourLyrics.app");
#elif defined(Q_OS_WIN)
    QString local = qEnvironmentVariable("LOCALAPPDATA");
    if (local.isEmpty())
        local = QDir::homePath() + QStringLiteral("/AppData/Local");
    return QDir::fromNativeSeparators(local) + QStringLiteral("/Programs/yourLyrics");
#elif defined(Q_OS_LINUX)
    return dataHome() + QStringLiteral("/yourLyrics");
#else
    return {};
#endif
}

QString AppInstaller::installedExecutable(const QString &root)
{
#if defined(Q_OS_MACOS)
    return root;
#elif defined(Q_OS_WIN)
    return root + QStringLiteral("/yourLyrics.exe");
#else
    return root + QStringLiteral("/yourLyrics");
#endif
}

QString AppInstaller::platform() const
{
#if defined(Q_OS_MACOS)
    return QStringLiteral("macos");
#elif defined(Q_OS_WIN)
    return QStringLiteral("windows");
#else
    return QStringLiteral("linux");
#endif
}

QString AppInstaller::folderName() const
{
#if defined(Q_OS_WIN)
    return QStringLiteral("Programs");
#else
    return QStringLiteral("Applications");
#endif
}

QString AppInstaller::targetDisplayPath() const
{
    return homeDisplay(m_uninstall ? sourceRoot() : targetRoot());
}

bool AppInstaller::replacing() const
{
    return !m_uninstall && QFileInfo::exists(targetRoot());
}

bool AppInstaller::canAddDesktopShortcut() const
{
#if defined(Q_OS_WIN)
    return !m_uninstall;
#else
    return false;
#endif
}

void AppInstaller::setDesktopShortcut(bool value)
{
    if (m_desktopShortcut == value)
        return;
    m_desktopShortcut = value;
    emit changed();
}

void AppInstaller::setFailed(const QString &message)
{
    qWarning().noquote() << "[installer]" << message;
    m_progressTimer.stop();
    m_error = message;
    m_state = Failed;
    emit changed();
}

void AppInstaller::install()
{
    if (m_uninstall || m_state == Working || m_state == Done)
        return;
    const QString source = sourceRoot();
    const QString target = targetRoot();
    const bool desktop = m_desktopShortcut;
    m_error.clear();
    m_progress = 0.0;
    m_state = Working;
    m_copied->store(0);
    m_total = std::max<qint64>(1, treeSize(source));
    m_progressTimer.start();
    emit changed();
    qInfo().noquote() << "[installer] Installing" << source << "->" << target;

    auto copied = m_copied;
    runInBackground(this, [source, target, desktop, copied]() -> QString {
        // Copy next to the destination first, then swap it in, so a failed
        // copy never leaves a half-installed app behind.
        const QString staging = target + QStringLiteral(".installing");
        removePath(staging);
        QDir().mkpath(QFileInfo(target).absolutePath());
        const QString copyError = copyTree(source, staging, *copied);
        if (!copyError.isEmpty()) {
            removePath(staging);
            return copyError;
        }

        QString old;
        if (QFileInfo::exists(target)) {
            old = target + QStringLiteral(".old-")
                + QString::number(QDateTime::currentMSecsSinceEpoch());
            if (!QDir().rename(target, old)) {
                removePath(staging);
                return QStringLiteral("yourLyrics is open from %1. Quit it and try again.")
                    .arg(homeDisplay(target));
            }
        }
        if (!QDir().rename(staging, target)) {
            if (!old.isEmpty())
                QDir().rename(old, target);
            removePath(staging);
            return QStringLiteral("Couldn't move yourLyrics into %1.")
                .arg(homeDisplay(QFileInfo(target).absolutePath()));
        }
        if (!old.isEmpty())
            removePath(old);
        return integrate(target, installedExecutable(target), desktop);
    }, [this](const QString &error) {
        if (!error.isEmpty()) {
            setFailed(error);
            return;
        }
        m_progressTimer.stop();
        m_progress = 1.0;
        m_state = Done;
        qInfo() << "[installer] Installed";
        emit changed();
    });
}

void AppInstaller::uninstall()
{
    if (!m_uninstall || m_state == Working || m_state == Done)
        return;
    const QString root = sourceRoot();
    m_state = Working;
    emit changed();
    SingModel::removeAll();
#if defined(Q_OS_WIN)
    QFile::remove(startMenuShortcut());
    QFile::remove(desktopShortcutPath());
    QSettings(QString::fromLatin1(kUninstallKey), QSettings::NativeFormat).remove(QString());
    // This exe lives in the folder being removed, so the folder is deleted by
    // a short-lived shell after this process has exited.
    const QString script = QStringLiteral("ping 127.0.0.1 -n 3 > nul & rmdir /s /q \"%1\"")
                               .arg(QDir::toNativeSeparators(root));
    QProcess::startDetached(QStringLiteral("cmd.exe"), {QStringLiteral("/c"), script},
                            QDir::tempPath());
#elif defined(Q_OS_LINUX)
    QFile::remove(dataHome() + QStringLiteral("/applications/yourlyrics.desktop"));
    QFile::remove(dataHome() + QStringLiteral("/icons/hicolor/256x256/apps/yourlyrics.png"));
    removePath(root);
#elif defined(Q_OS_MACOS)
    QFile::moveToTrash(root);
#endif
    m_progress = 1.0;
    m_state = Done;
    emit changed();
}

void AppInstaller::openInstalled()
{
    const QString target = targetRoot();
    bool started = false;
#if defined(Q_OS_MACOS)
    started = QProcess::startDetached(QStringLiteral("/usr/bin/open"), {QStringLiteral("-n"), target});
#else
    started = QProcess::startDetached(installedExecutable(target), {}, target);
#endif
    if (!started) {
        setFailed(QStringLiteral("Couldn't open the installed copy. Open it from %1.").arg(folderName()));
        return;
    }
    finish(Outcome::Quit);
}

void AppInstaller::skip()
{
    QSettings settings;
    QStringList skipped = settings.value(QString::fromLatin1(kSkippedKey)).toStringList();
    const QString here = canonical(sourceRoot());
    if (!skipped.contains(here))
        skipped.append(here);
    settings.setValue(QString::fromLatin1(kSkippedKey), skipped);
    finish(Outcome::Continue);
}

void AppInstaller::quit()
{
    finish(Outcome::Quit);
}

void AppInstaller::finish(Outcome outcome)
{
    m_outcome = outcome;
    emit finished();
}
