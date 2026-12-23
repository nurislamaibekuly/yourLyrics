#pragma once

#include <QByteArray>
#include <QJsonObject>
#include <QObject>
#include <QProcess>
#include <QTimer>
#include <QVariantList>

// macOS: the apps that have something to play, and the song of one of them.
// Runs vendor/media-sources only while it is needed.
class MediaSources final : public QObject
{
    Q_OBJECT

public:
    explicit MediaSources(QObject *parent = nullptr);
    ~MediaSources() override;

    // False once the helper turned out not to work on this version of macOS.
    bool supported() const { return !m_failed && !m_script.isEmpty(); }
    void setWatching(bool watching);
    void follow(const QString &id);
    // Reports the followed app's song again even when nothing changed.
    void repeat();
    void send(const QString &id, const QString &command);
    void seek(const QString &id, qint64 micros);
    void stop();

signals:
    void sourcesChanged(const QVariantList &sources);
    // An empty song: the app closed or has nothing to play.
    void songChanged(const QString &id, const QJsonObject &song);
    // The helper stopped answering for the app being followed.
    void lost();

private:
    void update();
    void quit();
    void write(const QByteArray &line);
    void read();

    QString m_script;
    QString m_library;
    QProcess *m_process = nullptr;
    QTimer m_restart;
    QTimer m_linger;
    QByteArray m_output;
    bool m_watching = false;
    QString m_followed;
    int m_quickExits = 0;
    qint64 m_startedAt = 0;
    bool m_failed = false;
};
