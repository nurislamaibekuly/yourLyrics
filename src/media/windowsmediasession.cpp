#include "windowsmediasession.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUuid>
#include <utility>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace {
constexpr auto kScriptResource = ":/windows-media/smtc.ps1";
constexpr qsizetype kMaxFrameSize = 8 * 1024 * 1024;
constexpr qsizetype kMaxQueuedCommands = 16;
}

WindowsMediaSession::WindowsMediaSession(QObject *parent)
    : QObject(parent)
{
#ifdef Q_OS_WIN
    m_process.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) {
        args->flags |= CREATE_NO_WINDOW;
    });
#endif
    m_pollTimer.setInterval(250);
    m_timeout.setInterval(6'000);
    m_timeout.setSingleShot(true);
    m_restartTimer.setInterval(750);
    m_restartTimer.setSingleShot(true);
    // After a helper restart, keep the last track on screen unless the new
    // helper still has not reported anything after this long.
    m_staleTimer.setInterval(10'000);
    m_staleTimer.setSingleShot(true);
    connect(&m_staleTimer, &QTimer::timeout, this, [this]() {
        emit snapshotReceived({{QStringLiteral("title"), QString()}});
    });

    m_server.setSocketOptions(QLocalServer::UserAccessOption);
    connect(&m_server, &QLocalServer::newConnection, this, [this]() {
        auto *socket = m_server.nextPendingConnection();
        if (m_socket || !m_running) {
            socket->disconnectFromServer();
            socket->deleteLater();
            return;
        }
        m_socket = socket;
        connect(socket, &QLocalSocket::readyRead, this, &WindowsMediaSession::readOutput);
        connect(socket, &QLocalSocket::disconnected, this, [this]() {
            m_process.kill();
        });
        refresh();
    });
    connect(&m_process, &QProcess::readyReadStandardError, this, [this]() {
        const QByteArray error = m_process.readAllStandardError().trimmed();
        if (!error.isEmpty())
            qWarning().noquote() << "[windows-media]" << QString::fromUtf8(error.left(4096));
    });
    connect(&m_process, &QProcess::finished, this, [this](int exitCode, QProcess::ExitStatus status) {
        if (m_running)
            qWarning() << "[windows-media] Helper exited, code" << exitCode
                       << (status == QProcess::CrashExit ? "(crashed)" : "") << "- restarting";
        reconnect();
    });
    connect(&m_process, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) {
            qWarning() << "[windows-media] Could not start helper:" << m_process.errorString();
            reconnect();
        }
    });
    connect(&m_pollTimer, &QTimer::timeout, this, &WindowsMediaSession::refresh);
    connect(&m_restartTimer, &QTimer::timeout, this, &WindowsMediaSession::launch);
    connect(&m_timeout, &QTimer::timeout, this, [this]() {
        qWarning() << "[windows-media] Helper timed out";
        m_process.kill();
    });
}

WindowsMediaSession::~WindowsMediaSession()
{
    stop();
}

void WindowsMediaSession::start()
{
    if (m_running)
        return;

    if (m_scriptPath.isEmpty() || !QFile::exists(m_scriptPath)) {
        QFile bundled(QString::fromLatin1(kScriptResource));
        if (!bundled.open(QIODevice::ReadOnly)) {
            qWarning() << "[windows-media] Bundled helper is unavailable";
            return;
        }
        const QByteArray script = bundled.readAll();
        if (script.isEmpty()) {
            qWarning() << "[windows-media] Bundled helper is empty";
            return;
        }
        // A plain file that is fully closed after writing. QTemporaryFile keeps
        // its handle locked on Windows, so PowerShell could not open the script.
        // The content hash in the name lets versions and instances share it.
        QString dir = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation);
        if (dir.isEmpty() || !QDir().mkpath(dir))
            dir = QDir::tempPath();
        const QByteArray hash = QCryptographicHash::hash(script, QCryptographicHash::Sha1).toHex().left(12);
        m_scriptPath = QDir(dir).filePath(QStringLiteral("smtc-%1.ps1").arg(QString::fromLatin1(hash)));
        if (!QFile::exists(m_scriptPath)) {
            QSaveFile out(m_scriptPath);
            if (!out.open(QIODevice::WriteOnly) || out.write(script) != script.size() || !out.commit()) {
                qWarning() << "[windows-media] Could not extract helper:" << out.errorString();
                m_scriptPath.clear();
                return;
            }
        }
    }

    m_running = true;
    launch();
}

void WindowsMediaSession::stop()
{
    m_running = false;
    m_restartTimer.stop();
    reconnect();
    if (m_process.state() != QProcess::NotRunning) {
        m_process.kill();
        m_process.waitForFinished(1000);
    }
}

void WindowsMediaSession::launch()
{
    // Keep requests off the redirected console input, which can stall after the first frame.
    const QString pipeName = QStringLiteral("yourLyrics-smtc-%1").arg(QUuid::createUuid().toString(QUuid::WithoutBraces));
    if (!m_server.listen(pipeName)) {
        qWarning() << "[windows-media] Could not open helper connection:" << m_server.errorString();
        reconnect();
        return;
    }
    const QDir windows(qEnvironmentVariable("SystemRoot", QStringLiteral("C:/Windows")));
    m_pollTimer.start();
    m_timeout.start();
    // The helper waits on WinRT tasks without a Windows message loop.
    m_process.start(windows.filePath(QStringLiteral("System32/WindowsPowerShell/v1.0/powershell.exe")),
                    {QStringLiteral("-NoLogo"), QStringLiteral("-NoProfile"),
                     QStringLiteral("-NonInteractive"), QStringLiteral("-MTA"), QStringLiteral("-ExecutionPolicy"),
                     QStringLiteral("Bypass"), QStringLiteral("-File"),
                     QDir::toNativeSeparators(m_scriptPath), QStringLiteral("-Serve"),
                     QStringLiteral("-PipeName"), pipeName}, QIODevice::ReadOnly);
}

void WindowsMediaSession::reconnect()
{
    m_timeout.stop();
    m_pollTimer.stop();
    if (m_socket) {
        m_socket->disconnect(this);
        m_socket->abort();
        m_socket->deleteLater();
        m_socket = nullptr;
    }
    m_server.close();
    m_pendingAction.clear();
    m_infoRequested = false;
    m_output.clear();
    m_commands.clear();
    m_snapshot = {};
    m_seekConfirmation.invalidate();
    m_infoError.clear();
    m_emptyPolls = 0;
    if (m_running) {
        if (!m_staleTimer.isActive())
            m_staleTimer.start();
        m_restartTimer.start();
    } else {
        m_staleTimer.stop();
    }
}

void WindowsMediaSession::refresh()
{
    if (m_pendingAction == QLatin1String("info"))
        return;
    m_infoRequested = true;
    sendNext();
}

void WindowsMediaSession::command(const QString &action)
{
    enqueue({{QStringLiteral("action"), action}});
}

void WindowsMediaSession::follow(const QString &id)
{
    if (m_followed == id)
        return;
    m_followed = id;
    // Commands still waiting were meant for the app shown so far.
    m_commands.clear();
    refresh();
}

void WindowsMediaSession::setWatching(bool watching)
{
    m_watching = watching;
    m_sourcesAge.invalidate();
    if (watching)
        refresh();
}

void WindowsMediaSession::seek(double seconds)
{
    const auto actionKey = QStringLiteral("action");
    const auto seekAction = QStringLiteral("seek");
    if (!m_commands.isEmpty() && m_commands.back().value(actionKey).toString() == seekAction)
        m_commands.removeLast();
    enqueue({{actionKey, seekAction}, {QStringLiteral("position"), seconds}});
}

void WindowsMediaSession::enqueue(QJsonObject request)
{
    if (m_process.state() != QProcess::Running || m_commands.size() >= kMaxQueuedCommands)
        return;
    m_commands.enqueue(std::move(request));
    sendNext();
}

void WindowsMediaSession::sendNext()
{
    if (!m_running || !m_socket || m_socket->state() != QLocalSocket::ConnectedState || !m_pendingAction.isEmpty())
        return;

    QJsonObject request;
    if (!m_commands.isEmpty()) {
        request = m_commands.dequeue();
    } else if (m_infoRequested) {
        m_infoRequested = false;
        request.insert(QStringLiteral("action"), QStringLiteral("info"));
        if (!m_followed.isEmpty())
            request.insert(QStringLiteral("follow"), m_followed);
        // Listing every app asks each of them for its song, so once a second is plenty.
        if (m_watching && (!m_sourcesAge.isValid() || m_sourcesAge.elapsed() >= 1000)) {
            m_sourcesAge.start();
            request.insert(QStringLiteral("sources"), true);
        }
    } else {
        return;
    }

    m_pendingAction = request.value(QStringLiteral("action")).toString();
    request.insert(QStringLiteral("id"), ++m_requestId);
    QByteArray line = QJsonDocument(request).toJson(QJsonDocument::Compact);
    line.append('\n');
    if (m_socket->write(line) != line.size()) {
        m_process.kill();
        return;
    }
    m_timeout.start();
}

void WindowsMediaSession::readOutput()
{
    m_output.append(m_socket->readAll());
    for (qsizetype end = m_output.indexOf('\n'); end >= 0; end = m_output.indexOf('\n')) {
        if (end > kMaxFrameSize) {
            m_process.kill();
            return;
        }
        const QByteArray line = m_output.first(end).trimmed();
        m_output.remove(0, end + 1);
        if (!line.startsWith("SMTC "))
            continue;
        const auto response = QJsonDocument::fromJson(line.sliced(5));
        if (response.isObject())
            receive(response.object());
    }
    if (m_output.size() > kMaxFrameSize)
        m_process.kill();
}

void WindowsMediaSession::receive(const QJsonObject &frame)
{
    const QString action = frame.value(QStringLiteral("action")).toString();
    if (m_pendingAction.isEmpty() || action != m_pendingAction
        || frame.value(QStringLiteral("id")).toInteger() != m_requestId)
        return;

    m_pendingAction.clear();
    m_timeout.stop();
    if (action != QLatin1String("info")) {
        if (!frame.value(QStringLiteral("ok")).toBool()) {
            qWarning() << "[windows-media]" << action << frame.value(QStringLiteral("error")).toString();
        } else if (action == QLatin1String("seek") && !m_snapshot.isEmpty()) {
            m_seekPosition = frame.value(QStringLiteral("position")).toDouble();
            m_seekAtMicros = QDateTime::currentMSecsSinceEpoch() * 1000;
            m_seekConfirmation.start();
            auto preview = m_snapshot;
            preview.insert(QStringLiteral("elapsedTime"), m_seekPosition);
            preview.insert(QStringLiteral("timestampEpochMicros"), m_seekAtMicros);
            emit snapshotReceived(preview);
        }
        m_infoRequested = true;
        sendNext();
        return;
    }
    if (!frame.value(QStringLiteral("ok")).toBool()) {
        const QString error = frame.value(QStringLiteral("error")).toString();
        if (m_infoError != error)
            qWarning() << "[windows-media] Could not read session:" << error;
        m_infoError = error;
        // Keep showing the current track through failed reads, as the
        // Electron app did; only an explicit "nothing playing" clears it.
        sendNext();
        return;
    }

    m_infoError.clear();
    m_staleTimer.stop();
    if (m_watching && frame.contains(QStringLiteral("sources"))) {
        // PowerShell writes a list of one as the entry itself.
        const QJsonValue listed = frame.value(QStringLiteral("sources"));
        const QJsonArray sources = listed.isObject() ? QJsonArray{listed} : listed.toArray();
        emit sourcesChanged(sources.toVariantList());
    }
    QJsonObject payload;
    const QString title = frame.value(QStringLiteral("title")).toString().trimmed();
    if (frame.value(QStringLiteral("active")).toBool() && !title.isEmpty()) {
        payload.insert(QStringLiteral("title"), title);
        payload.insert(QStringLiteral("artist"), frame.value(QStringLiteral("artist")).toString());
        payload.insert(QStringLiteral("album"), frame.value(QStringLiteral("album")).toString());
        payload.insert(QStringLiteral("bundleIdentifier"), frame.value(QStringLiteral("source")).toString());
        payload.insert(QStringLiteral("elapsedTime"), frame.value(QStringLiteral("position")).toDouble());
        const double sampledAt = frame.value(QStringLiteral("sampledAtMicros")).toDouble();
        if (sampledAt > 0)
            payload.insert(QStringLiteral("timestampEpochMicros"), sampledAt);
        payload.insert(QStringLiteral("duration"), frame.value(QStringLiteral("duration")).toDouble());
        payload.insert(QStringLiteral("playing"), frame.value(QStringLiteral("playing")).toBool());
        payload.insert(QStringLiteral("playbackRate"), frame.value(QStringLiteral("playbackRate")).toDouble(1));

        const QString thumbnail = frame.value(QStringLiteral("thumbnail")).toString();
        const qsizetype separator = thumbnail.indexOf(QLatin1String(";base64,"));
        const bool sameTrack = payload.value(QStringLiteral("title")) == m_snapshot.value(QStringLiteral("title"))
            && payload.value(QStringLiteral("artist")) == m_snapshot.value(QStringLiteral("artist"))
            && payload.value(QStringLiteral("album")) == m_snapshot.value(QStringLiteral("album"))
            && payload.value(QStringLiteral("bundleIdentifier")) == m_snapshot.value(QStringLiteral("bundleIdentifier"));
        const auto playing = QStringLiteral("playing");
        if (!sameTrack || payload.value(playing) != m_snapshot.value(playing))
            qInfo() << "[windows-media]" << (payload.value(playing).toBool() ? "Playing" : "Not playing") << title;
        // Commands queued during a poll belong to the previously displayed track.
        if (!sameTrack) {
            m_commands.clear();
            m_seekConfirmation.invalidate();
        }
        // SMTC can acknowledge a seek before the player publishes its new timeline.
        if (m_seekConfirmation.isValid() && (m_seekConfirmation.elapsed() >= 1500
                || sampledAt > m_snapshot.value(QStringLiteral("timestampEpochMicros")).toDouble()
                || payload.value(QStringLiteral("elapsedTime")) != m_snapshot.value(QStringLiteral("elapsedTime"))))
            m_seekConfirmation.invalidate();
        if (thumbnail.startsWith(QLatin1String("data:image/")) && separator >= 0) {
            payload.insert(QStringLiteral("artworkData"), thumbnail.sliced(separator + 8));
        } else if (sameTrack && m_snapshot.contains(QStringLiteral("artworkData"))) {
            payload.insert(QStringLiteral("artworkData"), m_snapshot.value(QStringLiteral("artworkData")));
        }
    } else {
        // Ignore short gaps between consecutive tracks.
        if (!m_snapshot.value(QStringLiteral("title")).toString().isEmpty() && ++m_emptyPolls < 3) {
            sendNext();
            return;
        }
        if (!m_snapshot.value(QStringLiteral("title")).toString().isEmpty())
            qInfo() << "[windows-media] Windows reports no active media session";
        payload.insert(QStringLiteral("title"), QString());
        m_commands.clear();
        m_seekConfirmation.invalidate();
    }
    if (!payload.value(QStringLiteral("title")).toString().isEmpty())
        m_emptyPolls = 0;
    m_snapshot = payload;
    if (m_seekConfirmation.isValid()) {
        payload.insert(QStringLiteral("elapsedTime"), m_seekPosition);
        payload.insert(QStringLiteral("timestampEpochMicros"), m_seekAtMicros);
    }
    emit snapshotReceived(payload);
    sendNext();
}
