#include "singmode.h"

#include <QCoreApplication>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QOperatingSystemVersion>
#include <QStandardPaths>

#include <algorithm>
#include <utility>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

SingMode::SingMode(QObject *parent)
    : QObject(parent)
{
#ifdef Q_OS_MACOS
    if (QOperatingSystemVersion::current()
        >= QOperatingSystemVersion(QOperatingSystemVersion::MacOS, 14, 2)) {
        const QFileInfo helper(QDir::cleanPath(QCoreApplication::applicationDirPath()
            + QStringLiteral("/../Resources/vendor/sing-mode/sing-mode")));
        if (helper.isExecutable())
            m_helperPath = helper.filePath();
        restorePlayer();
    }
#elif defined(Q_OS_WIN)
    // Capturing a single app needs Windows 10 2004.
    const QFileInfo helper(QCoreApplication::applicationDirPath() + QStringLiteral("/yourLyricsSing.exe"));
    if (QOperatingSystemVersion::current().microVersion() >= 19041 && helper.isExecutable())
        m_helperPath = helper.filePath();
    restorePlayer();
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    const QFileInfo helper(QCoreApplication::applicationDirPath() + QStringLiteral("/yourLyricsSing"));
    if (helper.isExecutable())
        m_helperPath = helper.filePath();
    restorePlayer();
#endif
}

SingMode::~SingMode()
{
    stopHelper();
}

void SingMode::setEnabled(bool enabled)
{
    enabled = enabled && available();
    if (m_enabled == enabled)
        return;
    m_enabled = enabled;
    if (m_enabled)
        startHelper();
    else
        stopHelper();
    emit enabledChanged();
}

void SingMode::setVocalsOnly(bool vocalsOnly)
{
    if (m_vocalsOnly == vocalsOnly)
        return;
    m_vocalsOnly = vocalsOnly;
    sendBalance();
    emit vocalsOnlyChanged();
    emit levelChanged();
}

void SingMode::setLevel(double level)
{
    level = std::clamp(level, 0.0, 1.0);
    double &current = m_vocalsOnly ? m_music : m_vocals;
    if (qFuzzyCompare(current + 1.0, level + 1.0))
        return;
    current = level;
    sendBalance();
    emit levelChanged();
}

void SingMode::resetLevel()
{
    setLevel(m_vocalsOnly ? kDefaultMusic : kDefaultVocals);
}

// The helper takes one number: 0 is no singer, 1 the song as recorded, 2 only the singer.
QByteArray SingMode::balance() const
{
    return QByteArray::number(m_vocalsOnly ? 2.0 - m_music : m_vocals, 'f', 3);
}

void SingMode::sendBalance()
{
#if QT_CONFIG(process)
    if (m_process)
        m_process->write(balance() + '\n');
#endif
}

void SingMode::setTargetBundleId(const QString &bundleId)
{
#if defined(Q_OS_MACOS) && QT_CONFIG(process)
    // The player may have been closed while it was turned down.
    if (!m_process)
        restorePlayer();
#endif
    // Players report nothing for a moment between songs: stay with the last one.
    if (bundleId.isEmpty() || m_target == bundleId)
        return;
    m_target = bundleId;
    if (m_enabled) {
        stopHelper();
        startHelper();
    }
}

void SingMode::startHelper()
{
#if QT_CONFIG(process)
    if (m_process || m_target.isEmpty())
        return;
    auto *process = new QProcess(this);
    m_process = process;
    process->setProgram(m_helperPath);
    QStringList arguments{m_target, QString::fromLatin1(balance())};
    if (!m_modelFolder.isEmpty())
        arguments.append(m_modelFolder);
    process->setArguments(arguments);
    process->setProcessChannelMode(QProcess::ForwardedErrorChannel);
#ifdef Q_OS_WIN
    process->setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) {
        args->flags |= CREATE_NO_WINDOW;
    });
#endif
    connect(process, &QProcess::readyReadStandardOutput, this, &SingMode::readStatus);
    // Only reached when the helper ends by itself: stopHelper() disconnects first.
    const auto gaveUp = [this, process]() {
        if (m_process != process)
            return;
        qWarning() << "[sing-mode] helper stopped; the player has its own sound again";
        restorePlayer();
        setEnabled(false);
        emit failed();
    };
    connect(process, &QProcess::finished, this, gaveUp);
    connect(process, &QProcess::errorOccurred, this, [gaveUp](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            gaveUp();
    });
    process->start();
#endif
}

void SingMode::stopHelper()
{
#if QT_CONFIG(process)
    if (QProcess *process = std::exchange(m_process, nullptr)) {
        process->disconnect(this);
        // Closing its input asks it to clean up and quit.
        process->closeWriteChannel();
        if (process->state() != QProcess::NotRunning && !process->waitForFinished(1500)) {
            process->kill();
            process->waitForFinished(500);
            restorePlayer();
        }
        process->deleteLater();
    }
#endif
    setDelay(0.0);
    setBoost(1.0);
}

// The helper turns the player down, on Windows in the volume mixer and on macOS in
// the player itself. If it was killed before it could undo that, its note is still there.
void SingMode::restorePlayer()
{
#ifdef Q_OS_MACOS
    const QString note = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/yourLyrics/sing-restore.txt");
    if (!m_helperPath.isEmpty() && QFileInfo::exists(note))
        QProcess::startDetached(m_helperPath, {QStringLiteral("--restore")});
#elif defined(Q_OS_WIN)
    const QString note = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/yourLyrics/sing-restore.txt");
    if (!m_helperPath.isEmpty() && QFileInfo::exists(note)) {
        QProcess restore;
        restore.setProgram(m_helperPath);
        restore.setArguments({QStringLiteral("--restore")});
        restore.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) {
            args->flags |= CREATE_NO_WINDOW;
        });
        restore.startDetached();
    }
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // There the player sits in a hidden output, which the helper finds by its name.
    if (!m_helperPath.isEmpty())
        QProcess::startDetached(m_helperPath, {QStringLiteral("--restore")});
#endif
}

void SingMode::readStatus()
{
#if QT_CONFIG(process)
    while (m_process && m_process->canReadLine()) {
        const QByteArray line = m_process->readLine().trimmed();
        qInfo().noquote() << "[sing-mode]" << line;
        const QJsonObject status = QJsonDocument::fromJson(line).object();
        const QString state = status.value(QStringLiteral("state")).toString();
        const bool running = state == QLatin1String("running");
        if (state == QLatin1String("unheard"))
            emit unheard();
        setDelay(running ? status.value(QStringLiteral("latency")).toDouble() : 0.0);
        setBoost(running ? status.value(QStringLiteral("boost")).toDouble(1.0) : 1.0);
    }
#endif
}

void SingMode::setBoost(double boost)
{
    if (qFuzzyCompare(m_boost, boost))
        return;
    m_boost = boost;
    emit boostChanged();
}

void SingMode::setDelay(double delay)
{
    if (qFuzzyCompare(m_delay + 1.0, delay + 1.0))
        return;
    m_delay = delay;
    emit delayChanged();
}
