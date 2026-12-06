#pragma once

#include <QNetworkAccessManager>
#include <QObject>
#include <QPointer>
#include <QSettings>
#include <QString>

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
    Q_PROPERTY(QString skippedVersion READ skippedVersion NOTIFY skippedVersionChanged)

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
    QString skippedVersion() const { return m_skippedVersion; }

    Q_INVOKABLE void check(bool manual = false);
    Q_INVOKABLE void openDownload();
    Q_INVOKABLE void openReleasePage();
    Q_INVOKABLE void skipCurrentVersion();

    static bool isNewerVersion(const QString &candidate, const QString &current);

signals:
    void stateChanged();
    void skippedVersionChanged();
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
    QString m_skippedVersion;
};
