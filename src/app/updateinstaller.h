#pragma once

#include <QByteArray>
#include <QList>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QUrl>

class QFile;
class QNetworkReply;
class QCryptographicHash;

// Installs a desktop release in place, downloading only the parts that
// changed. Each release publishes, per platform, a manifest listing every file
// of the app with its SHA-256, grouped into components (app, assets, runtime)
// that are each shipped as a .tgz. Components whose files already match are
// skipped, so a QML or code change downloads the app component only.
class UpdateInstaller final : public QObject
{
    Q_OBJECT
public:
    enum class State { Idle, Preparing, Downloading, Installing, Ready, Failed };

    explicit UpdateInstaller(QObject *parent = nullptr);

    // "macos-arm64", "macos-x64", "windows-x64", "linux-x64"; empty elsewhere.
    static QString platformKey();
    // The folder that holds the whole app: the .app bundle or the exe's folder.
    static QString installRoot();
    // Removes what a previous update left behind (old files, downloads).
    static void cleanupAfterUpdate();
    // Why this copy can't update itself where it is, or empty.
    static QString blockedReason();

    bool supported() const;
    void start(const QUrl &manifestUrl, const QString &version);
    // Android: downloads the whole APK, which restartApp() then gives to the system's installer.
    void startPackage(const QUrl &url, const QString &version, const QByteArray &sha256, qint64 size);
    void restartApp();

    State state() const { return m_state; }
    double progress() const { return m_progress; }
    qint64 downloadBytes() const { return m_downloadBytes; }
    QString error() const { return m_error; }
    // True when installing here is impossible (e.g. a read-only location), so
    // the caller should send the user to the download page instead.
    bool needsManualDownload() const { return m_manualDownload; }

signals:
    void changed();

public:
    struct FileEntry {
        QString path;
        QByteArray sha256;
        qint64 size = 0;
        QString link;
    };
    struct Component {
        QString name;
        QString archive;
        QByteArray sha256;
        qint64 size = 0;
        QList<FileEntry> files;
    };

private:
    void setState(State state);
    void fail(const QString &message, bool manualDownload = false);
    void onManifest(const QByteArray &body);
    void downloadNext();
    void extractNext();
    void installStaged();

    QNetworkAccessManager m_nam;
    QPointer<QNetworkReply> m_reply;
    QFile *m_out = nullptr;
    QCryptographicHash *m_hash = nullptr;

    State m_state = State::Idle;
    double m_progress = 0.0;
    qint64 m_downloadBytes = 0;
    qint64 m_doneBytes = 0;
    QString m_error;
    bool m_manualDownload = false;

    QTimer m_packagePoll;
    QUrl m_manifestUrl;
    QString m_version;
    QString m_workDir;
    QList<Component> m_pending;
    int m_index = 0;
};
