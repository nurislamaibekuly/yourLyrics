#pragma once

#include <QByteArray>
#include <QDateTime>
#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSettings>
#include <QString>
#include <QUrl>

#include "app/updateinstaller.h"

class QNetworkReply;

// Checks GitHub Releases (nurislamaibekuly/yourLyrics) for newer versions.
class UpdateChecker final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool checking READ checking NOTIFY stateChanged)
    Q_PROPERTY(bool updateAvailable READ updateAvailable NOTIFY stateChanged)
    Q_PROPERTY(QString currentVersion READ currentVersion CONSTANT)
    Q_PROPERTY(QString version READ version NOTIFY stateChanged)
    Q_PROPERTY(QString notes READ notes NOTIFY stateChanged)
    Q_PROPERTY(QString sizeText READ sizeText NOTIFY stateChanged)
    Q_PROPERTY(QString releaseUrl READ releaseUrl NOTIFY stateChanged)
    Q_PROPERTY(QString downloadUrl READ downloadUrl NOTIFY stateChanged)
    // In-place install: "idle", "preparing", "downloading", "installing", "ready", "failed"
    Q_PROPERTY(bool canInstall READ canInstall NOTIFY stateChanged)
    Q_PROPERTY(QString installState READ installState NOTIFY installChanged)
    Q_PROPERTY(double installProgress READ installProgress NOTIFY installChanged)
    Q_PROPERTY(QString installError READ installError NOTIFY installChanged)
    // Something to know before pressing the button, such as why it opens the browser.
    Q_PROPERTY(QString installHint READ installHint NOTIFY installChanged)
    Q_PROPERTY(bool installBusy READ installBusy NOTIFY installChanged)
    Q_PROPERTY(QString actionText READ actionText NOTIFY installChanged)

public:
    explicit UpdateChecker(QObject *parent = nullptr);

    bool checking() const { return m_checking; }
    bool updateAvailable() const { return m_updateAvailable; }
    QString currentVersion() const { return m_currentVersion; }
    QString version() const { return m_version; }
    QString notes() const { return m_notes; }
    QString sizeText() const { return m_sizeText; }
    QString releaseUrl() const { return m_releaseUrl; }
    QString downloadUrl() const { return m_downloadUrl; }
    bool canInstall() const;
    QString installHint() const;
    QString installState() const;
    double installProgress() const { return m_installer.progress(); }
    QString installError() const { return m_installer.error(); }
    bool installBusy() const;
    QString actionText() const;

    Q_INVOKABLE void check(bool manual = false);
    Q_INVOKABLE void openDownload();
    Q_INVOKABLE void openReleasePage();
    // Whether to bring the update up unasked: once a day for each version.
    Q_INVOKABLE bool reminderDue() const;
    // The update was shown or put off, so it stays quiet for a day.
    Q_INVOKABLE void remindLater();
    // Checks again if the last check is a few hours old, and says so with checkFinished.
    Q_INVOKABLE void checkIfStale();
    // The "Update Now" button: installs in place when possible, restarts once
    // installed, and falls back to the download page otherwise.
    Q_INVOKABLE void startUpdate();

    static bool isNewerVersion(const QString &candidate, const QString &current);

signals:
    void stateChanged();
    void installChanged();
    void checkFinished(bool manual, bool ok, bool updateAvailable);

private:
    void applyReleaseJson(const QByteArray &payload, bool manual);

    QNetworkAccessManager m_nam;
    QPointer<QNetworkReply> m_activeReply;
    QSettings m_settings;

    bool m_checking = false;
    bool m_updateAvailable = false;
    QString m_currentVersion;
    QString m_version;
    QString m_notes;
    QString m_sizeText;
    QString m_releaseUrl;
    QString m_downloadUrl;
    QDateTime m_lastCheck;
    QUrl m_manifestUrl;
    // Android: the APK for this device, with the hash GitHub lists for it.
    QByteArray m_packageHash;
    qint64 m_packageSize = 0;
    UpdateInstaller m_installer;
};
