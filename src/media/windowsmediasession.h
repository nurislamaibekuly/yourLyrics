#pragma once

#include <QElapsedTimer>
#include <QJsonObject>
#include <QLocalServer>
#include <QLocalSocket>
#include <QProcess>
#include <QQueue>
#include <QTimer>
#include <QVariantList>

// Owns the bundled Windows SMTC helper and its local named-pipe connection.
class WindowsMediaSession final : public QObject
{
    Q_OBJECT

public:
    explicit WindowsMediaSession(QObject *parent = nullptr);
    ~WindowsMediaSession() override;

    void start();
    void stop();
    void refresh();
    void command(const QString &action);
    void seek(double seconds);
    // Prefers this app over the one Windows has in front while it is open; empty stops that.
    void follow(const QString &id);
    void setWatching(bool watching);

signals:
    void snapshotReceived(const QJsonObject &payload);
    void sourcesChanged(const QVariantList &sources);

private:
    void launch();
    void reconnect();
    void enqueue(QJsonObject request);
    void sendNext();
    void readOutput();
    void receive(const QJsonObject &frame);

    QString m_scriptPath;
    QProcess m_process;
    QLocalServer m_server;
    QLocalSocket *m_socket = nullptr;
    QTimer m_pollTimer;
    QTimer m_timeout;
    QTimer m_restartTimer;
    QTimer m_staleTimer;
    QByteArray m_output;
    QQueue<QJsonObject> m_commands;
    QJsonObject m_snapshot;
    QElapsedTimer m_seekConfirmation;
    qint64 m_seekAtMicros = 0;
    double m_seekPosition = 0;
    QString m_followed;
    bool m_watching = false;
    QElapsedTimer m_sourcesAge;
    QString m_pendingAction;
    QString m_infoError;
    qint64 m_requestId = 0;
    int m_emptyPolls = 0;
    bool m_running = false;
    bool m_infoRequested = false;
};
