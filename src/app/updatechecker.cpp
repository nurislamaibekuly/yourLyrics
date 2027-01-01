#include "app/updatechecker.h"

#include <QCoreApplication>
#include <QDesktopServices>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSysInfo>
#include <QTimer>
#include <QUrl>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#include <QThread>
#endif

#include <algorithm>
#include <cmath>

namespace {

#ifdef YOURLYRICS_INSIDER_FEED
// Insider builds update from their own list, in the same format (scripts/insider/).
constexpr const char *kReleasesApi = YOURLYRICS_INSIDER_FEED;
#else
constexpr const char *kReleasesApi = "https://api.github.com/repos/nurislamaibekuly/yourLyrics/releases/latest";
#endif
constexpr const char *kUserAgent = "yourLyrics (https://github.com/nurislamaibekuly/yourLyrics)";
constexpr int kTimeoutMs = 8000;
constexpr qint64 kRecheckSeconds = 6 * 60 * 60;
constexpr qint64 kRemindSeconds = 24 * 60 * 60;

struct ParsedSemver {
    bool valid = false;
    int major = 0;
    int minor = 0;
    int patch = 0;
    QStringList prerelease;
};

ParsedSemver parseSemver(const QString &raw)
{
    ParsedSemver out;
    QString s = raw.trimmed();
    if (s.startsWith(QLatin1Char('v'), Qt::CaseInsensitive))
        s = s.mid(1);
    const int plusIdx = s.indexOf(QLatin1Char('+'));
    if (plusIdx >= 0)
        s = s.left(plusIdx);

    QString pre;
    const int dashIdx = s.indexOf(QLatin1Char('-'));
    if (dashIdx >= 0) {
        pre = s.mid(dashIdx + 1);
        s = s.left(dashIdx);
    }

    const QStringList parts = s.split(QLatin1Char('.'));
    if (parts.isEmpty() || parts.size() > 3)
        return out;

    bool ok0 = false, ok1 = true, ok2 = true;
    out.major = parts[0].toInt(&ok0);
    if (parts.size() > 1)
        out.minor = parts[1].toInt(&ok1);
    if (parts.size() > 2)
        out.patch = parts[2].toInt(&ok2);
    if (!ok0 || !ok1 || !ok2 || out.major < 0 || out.minor < 0 || out.patch < 0)
        return out;

    if (!pre.isEmpty())
        out.prerelease = pre.split(QLatin1Char('.'), Qt::SkipEmptyParts);
    out.valid = true;
    return out;
}

QString formatDownloadSize(qint64 bytes)
{
    if (bytes <= 0)
        return {};
    const double mb = static_cast<double>(bytes) / (1024.0 * 1024.0);
    if (mb >= 1024.0)
        return QString::number(mb / 1024.0, 'f', 2) + QStringLiteral(" GB");
    return QString::number(std::max<int>(1, static_cast<int>(std::round(mb)))) + QStringLiteral(" MB");
}

QString pickPlatformAssetUrl(const QJsonArray &assets, qint64 *pickedBytesOut, QByteArray *hashOut)
{
    auto findMatch = [&](const QRegularExpression &re) -> QString {
        for (const QJsonValue &v : assets) {
            const QJsonObject obj = v.toObject();
            const QString name = obj.value(QStringLiteral("name")).toString();
            const QString url = obj.value(QStringLiteral("browser_download_url")).toString();
            if (!url.isEmpty() && re.match(name).hasMatch()) {
                // "sha256:<64 hex digits>"
                const QString digest = obj.value(QStringLiteral("digest")).toString();
                if (hashOut && digest.startsWith(QLatin1String("sha256:")) && digest.size() == 71)
                    *hashOut = digest.mid(7).toLatin1().toLower();
                if (pickedBytesOut)
                    *pickedBytesOut = static_cast<qint64>(obj.value(QStringLiteral("size")).toDouble(0.0));
                return url;
            }
        }
        return {};
    };

#if defined(Q_OS_MACOS)
    const QString arch = QSysInfo::currentCpuArchitecture().toLower();
    const bool isArm = arch.contains(QLatin1String("arm")) || arch.contains(QLatin1String("aarch64"));
    if (isArm) {
        const QString armUrl = findMatch(QRegularExpression(QStringLiteral("macos-arm64.*\\.zip$"), QRegularExpression::CaseInsensitiveOption));
        if (!armUrl.isEmpty())
            return armUrl;
    } else {
        const QString x64Url = findMatch(QRegularExpression(QStringLiteral("macos-x64.*\\.zip$"), QRegularExpression::CaseInsensitiveOption));
        if (!x64Url.isEmpty())
            return x64Url;
    }
    return findMatch(QRegularExpression(QStringLiteral("macos.*\\.zip$"), QRegularExpression::CaseInsensitiveOption));
#elif defined(Q_OS_ANDROID)
    const QString arch = QSysInfo::currentCpuArchitecture().toLower();
    if (arch.contains(QLatin1String("arm64")) || arch.contains(QLatin1String("aarch64"))) {
        const QString u = findMatch(QRegularExpression(QStringLiteral("android-arm64.*\\.apk$"), QRegularExpression::CaseInsensitiveOption));
        if (!u.isEmpty())
            return u;
    } else if (arch.contains(QLatin1String("arm"))) {
        const QString u = findMatch(QRegularExpression(QStringLiteral("android-armeabi.*\\.apk$"), QRegularExpression::CaseInsensitiveOption));
        if (!u.isEmpty())
            return u;
    } else if (arch.contains(QLatin1String("x86_64"))) {
        const QString u = findMatch(QRegularExpression(QStringLiteral("android-x86_64.*\\.apk$"), QRegularExpression::CaseInsensitiveOption));
        if (!u.isEmpty())
            return u;
    }
    return findMatch(QRegularExpression(QStringLiteral("\\.apk$"), QRegularExpression::CaseInsensitiveOption));
#elif defined(Q_OS_WIN)
    return findMatch(QRegularExpression(QStringLiteral("windows.*\\.(zip|exe)$"), QRegularExpression::CaseInsensitiveOption));
#else
    return findMatch(QRegularExpression(QStringLiteral("linux-x64\\.(tar\\.gz|AppImage)$"), QRegularExpression::CaseInsensitiveOption));
#endif
}

} // namespace

UpdateChecker::UpdateChecker(QObject *parent)
    : QObject(parent)
    , m_currentVersion(QCoreApplication::applicationVersion().isEmpty()
          ? QStringLiteral("0.7.2")
          : QCoreApplication::applicationVersion())
{
    connect(&m_installer, &UpdateInstaller::changed, this, [this]() {
        // Once the changed parts are known, show their size instead of the full download.
        if (m_installer.downloadBytes() > 0)
            m_sizeText = formatDownloadSize(m_installer.downloadBytes());
        emit installChanged();
        emit stateChanged();
    });
#ifndef Q_OS_ANDROID
    // Delete what the last update left behind, once the old process is surely
    // gone (Windows can't delete a running executable).
    QTimer::singleShot(8000, this, [this]() {
        if (m_installer.state() == UpdateInstaller::State::Idle)
            UpdateInstaller::cleanupAfterUpdate();
    });
#endif
}

QString UpdateChecker::installState() const
{
    switch (m_installer.state()) {
    case UpdateInstaller::State::Idle: return QStringLiteral("idle");
    case UpdateInstaller::State::Preparing: return QStringLiteral("preparing");
    case UpdateInstaller::State::Downloading: return QStringLiteral("downloading");
    case UpdateInstaller::State::Installing: return QStringLiteral("installing");
    case UpdateInstaller::State::Ready: return QStringLiteral("ready");
    case UpdateInstaller::State::Failed: return QStringLiteral("failed");
    }
    return QStringLiteral("idle");
}

bool UpdateChecker::canInstall() const
{
#ifdef Q_OS_ANDROID
    return !m_packageHash.isEmpty() && m_packageSize > 0;
#else
    return !m_manifestUrl.isEmpty() && m_installer.supported();
#endif
}

QString UpdateChecker::installHint() const
{
    if (!m_updateAvailable)
        return {};
#ifdef Q_OS_ANDROID
    if (canInstall() && m_installer.state() != UpdateInstaller::State::Failed)
        return QStringLiteral("Android asks before it installs. The first time, allow yourLyrics to install apps.");
    return {};
#else
    return UpdateInstaller::blockedReason();
#endif
}

bool UpdateChecker::installBusy() const
{
    const auto s = m_installer.state();
    return s == UpdateInstaller::State::Preparing || s == UpdateInstaller::State::Downloading
        || s == UpdateInstaller::State::Installing;
}

QString UpdateChecker::actionText() const
{
    switch (m_installer.state()) {
    case UpdateInstaller::State::Preparing: return QStringLiteral("Checking what changed…");
    case UpdateInstaller::State::Downloading:
        return QStringLiteral("Downloading… %1%").arg(qRound(m_installer.progress() * 100.0));
    case UpdateInstaller::State::Installing: return QStringLiteral("Installing…");
    case UpdateInstaller::State::Ready:
#ifdef Q_OS_ANDROID
        return QStringLiteral("Install Update");
#else
        return QStringLiteral("Restart to Update");
#endif
    case UpdateInstaller::State::Failed:
        return m_installer.needsManualDownload() ? QStringLiteral("Download in Browser") : QStringLiteral("Try Again");
    case UpdateInstaller::State::Idle: break;
    }
    return canInstall() ? QStringLiteral("Update Now") : QStringLiteral("Download in Browser");
}

void UpdateChecker::startUpdate()
{
    if (m_installer.state() == UpdateInstaller::State::Ready) {
        m_installer.restartApp();
        return;
    }
    if (installBusy())
        return;
    if (!canInstall() || m_installer.needsManualDownload()) {
        openDownload();
        return;
    }
#ifdef Q_OS_ANDROID
    m_installer.startPackage(QUrl(m_downloadUrl), m_version, m_packageHash, m_packageSize);
#else
    m_installer.start(m_manifestUrl, m_version);
#endif
}

bool UpdateChecker::isNewerVersion(const QString &candidate, const QString &current)
{
    const ParsedSemver a = parseSemver(candidate);
    const ParsedSemver b = parseSemver(current);
    if (!a.valid || !b.valid)
        return false;
    if (a.major != b.major) return a.major > b.major;
    if (a.minor != b.minor) return a.minor > b.minor;
    if (a.patch != b.patch) return a.patch > b.patch;

    if (a.prerelease.isEmpty() && b.prerelease.isEmpty())
        return false;
    if (a.prerelease.isEmpty())
        return true;
    if (b.prerelease.isEmpty())
        return false;

    const int count = std::min(a.prerelease.size(), b.prerelease.size());
    for (int i = 0; i < count; ++i) {
        const QString &sa = a.prerelease[i];
        const QString &sb = b.prerelease[i];
        if (sa == sb)
            continue;
        bool naOk = false, nbOk = false;
        const int na = sa.toInt(&naOk);
        const int nb = sb.toInt(&nbOk);
        if (naOk && nbOk)
            return na > nb;
        if (naOk != nbOk)
            return !naOk;
        return sa > sb;
    }
    return a.prerelease.size() > b.prerelease.size();
}

void UpdateChecker::check(bool manual)
{
    if (m_checking)
        return;
    // An update that is under way or waiting to restart keeps its version until it's done.
    if (installBusy() || m_installer.state() == UpdateInstaller::State::Ready) {
        if (manual)
            emit checkFinished(true, true, true);
        return;
    }
    m_checking = true;
    emit stateChanged();

#ifdef Q_OS_ANDROID
    QPointer<UpdateChecker> self(this);
    QThread *worker = QThread::create([self, manual]() {
        QByteArray body;
        int status = 0;
        const QJniObject jUrl = QJniObject::fromString(QString::fromLatin1(kReleasesApi));
        const QJniObject jUa = QJniObject::fromString(QString::fromLatin1(kUserAgent));
        const QJniObject jAccept = QJniObject::fromString(QStringLiteral("application/vnd.github+json"));
        const QJniObject arrObj = QJniObject::callStaticObjectMethod(
            "com/nurislamaibekuly/yourlyrics/HttpBridge",
            "get",
            "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;II)[B",
            jUrl.object<jstring>(),
            jUa.object<jstring>(),
            jAccept.object<jstring>(),
            static_cast<jint>(kTimeoutMs),
            static_cast<jint>(512 * 1024));
        if (arrObj.isValid()) {
            QJniEnvironment env;
            auto jbytes = arrObj.object<jbyteArray>();
            const jsize len = env->GetArrayLength(jbytes);
            if (len >= 4) {
                QByteArray raw(len, Qt::Uninitialized);
                env->GetByteArrayRegion(jbytes, 0, len, reinterpret_cast<jbyte *>(raw.data()));
                const auto *u = reinterpret_cast<const unsigned char *>(raw.constData());
                status = (int(u[0]) << 24) | (int(u[1]) << 16) | (int(u[2]) << 8) | int(u[3]);
                if (status >= 200 && status < 300 && len > 4)
                    body = raw.mid(4);
            }
        }
        QMetaObject::invokeMethod(self.data(), [self, manual, status, body]() {
            if (!self)
                return;
            if (status >= 200 && status < 300 && !body.isEmpty()) {
                self->applyReleaseJson(body, manual);
            } else {
                self->m_checking = false;
                emit self->stateChanged();
                emit self->checkFinished(manual, false, false);
            }
        }, Qt::QueuedConnection);
    });
    connect(worker, &QThread::finished, worker, &QObject::deleteLater);
    worker->start();
#else
    if (m_activeReply) {
        m_activeReply->abort();
        m_activeReply->deleteLater();
    }
    QNetworkRequest req(QUrl(QString::fromLatin1(kReleasesApi)));
    req.setRawHeader("Accept", "application/vnd.github+json");
    req.setRawHeader("User-Agent", kUserAgent);
    req.setTransferTimeout(kTimeoutMs);

    QNetworkReply *reply = m_nam.get(req);
    m_activeReply = reply;
    connect(reply, &QNetworkReply::finished, this, [this, reply, manual]() {
        const bool ok = (reply->error() == QNetworkReply::NoError);
        const QByteArray payload = ok ? reply->readAll() : QByteArray();
        reply->deleteLater();
        if (m_activeReply == reply)
            m_activeReply = nullptr;

        if (ok && !payload.isEmpty()) {
            applyReleaseJson(payload, manual);
        } else {
            m_checking = false;
            emit stateChanged();
            emit checkFinished(manual, false, false);
        }
    });
#endif
}

void UpdateChecker::applyReleaseJson(const QByteArray &payload, bool manual)
{
    m_checking = false;
    // Pressed while this check was on its way: the version being installed stays.
    if (installBusy() || m_installer.state() == UpdateInstaller::State::Ready) {
        emit stateChanged();
        emit checkFinished(manual, true, true);
        return;
    }
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(payload, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject()) {
        emit stateChanged();
        emit checkFinished(manual, false, false);
        return;
    }

    const QJsonObject obj = doc.object();
    const QString tag = obj.value(QStringLiteral("tag_name")).toString().trimmed();
    const QString htmlUrl = obj.value(QStringLiteral("html_url")).toString().trimmed();
    if (tag.isEmpty() || htmlUrl.isEmpty()) {
        emit stateChanged();
        emit checkFinished(manual, false, false);
        return;
    }

    QString ver = tag;
    if (ver.startsWith(QLatin1Char('v'), Qt::CaseInsensitive))
        ver = ver.mid(1);

    const QJsonArray assets = obj.value(QStringLiteral("assets")).toArray();
    qint64 pickedBytes = 0;
    QByteArray pickedHash;
    const QString assetUrl = pickPlatformAssetUrl(assets, &pickedBytes, &pickedHash);
    qint64 totalBytes = 0;
    for (const QJsonValue &v : assets)
        totalBytes += static_cast<qint64>(v.toObject().value(QStringLiteral("size")).toDouble(0.0));

    m_lastCheck = QDateTime::currentDateTimeUtc();
    m_packageHash = assetUrl.isEmpty() ? QByteArray() : pickedHash;
    m_packageSize = assetUrl.isEmpty() ? 0 : pickedBytes;
    m_version = ver;
    m_notes = obj.value(QStringLiteral("body")).toString();
    m_sizeText = formatDownloadSize(pickedBytes > 0 ? pickedBytes : totalBytes);
    m_releaseUrl = htmlUrl;
    m_downloadUrl = !assetUrl.isEmpty() ? assetUrl : htmlUrl;

    // Per-platform manifest for installing only what changed.
    m_manifestUrl.clear();
    const QString platform = UpdateInstaller::platformKey();
    if (!platform.isEmpty()) {
        const QString manifestName = QStringLiteral("-%1.update.json").arg(platform);
        for (const QJsonValue &v : assets) {
            const QJsonObject a = v.toObject();
            if (a.value(QStringLiteral("name")).toString().endsWith(manifestName)) {
                m_manifestUrl = QUrl(a.value(QStringLiteral("browser_download_url")).toString());
                break;
            }
        }
    }
    m_updateAvailable = isNewerVersion(m_version, m_currentVersion);
#ifdef Q_OS_ANDROID
    if (!m_updateAvailable)
        UpdateInstaller::cleanupAfterUpdate();
#endif

    emit stateChanged();
    emit installChanged();
    emit checkFinished(manual, true, m_updateAvailable);
}

void UpdateChecker::openDownload()
{
    const QString target = !m_downloadUrl.isEmpty() ? m_downloadUrl : m_releaseUrl;
    if (!target.isEmpty())
        QDesktopServices::openUrl(QUrl(target));
}

void UpdateChecker::openReleasePage()
{
    if (!m_releaseUrl.isEmpty())
        QDesktopServices::openUrl(QUrl(m_releaseUrl));
}

bool UpdateChecker::reminderDue() const
{
    if (!m_updateAvailable || installBusy())
        return false;
    if (m_settings.value(QStringLiteral("updates/remindedVersion")).toString() != m_version)
        return true;
    const QDateTime last = m_settings.value(QStringLiteral("updates/remindedAt")).toDateTime();
    const qint64 age = last.secsTo(QDateTime::currentDateTimeUtc());
    // A clock that was set back would otherwise keep it quiet for good.
    return !last.isValid() || age < 0 || age >= kRemindSeconds;
}

void UpdateChecker::remindLater()
{
    if (m_version.isEmpty())
        return;
    m_settings.setValue(QStringLiteral("updates/remindedVersion"), m_version);
    m_settings.setValue(QStringLiteral("updates/remindedAt"), QDateTime::currentDateTimeUtc());
}

void UpdateChecker::checkIfStale()
{
    const qint64 age = m_lastCheck.isValid() ? m_lastCheck.secsTo(QDateTime::currentDateTimeUtc()) : -1;
    if (age < 0 || age >= kRecheckSeconds)
        check(false);
}
