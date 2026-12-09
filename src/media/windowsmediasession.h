#pragma once

#include <QJsonObject>
#include <QProcess>
#include <QQueue>
#include <QTimer>

// Owns the bundled Windows SMTC helper and its newline-delimited JSON connection.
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

signals:
    void snapshotReceived(const QJsonObject &payload);

private:
    void launch();
    void reconnect();
    void enqueue(QJsonObject request);
    void sendNext();
    void readOutput();
    void receive(const QJsonObject &frame);

    QString m_scriptPath;
    QProcess m_process;
    QTimer m_pollTimer;
    QTimer m_timeout;
    QTimer m_restartTimer;
    QTimer m_staleTimer;
    QByteArray m_output;
    QQueue<QJsonObject> m_commands;
    QJsonObject m_snapshot;
    QString m_pendingAction;
    QString m_infoError;
    qint64 m_requestId = 0;
    int m_infoFailures = 0;
    int m_emptyPolls = 0;
    bool m_running = false;
    bool m_infoRequested = false;
};
