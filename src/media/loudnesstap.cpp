#include "loudnesstap.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#endif

#include <algorithm>
#include <cmath>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

namespace {

// Loudness tap timing and default pulse gain constants.
constexpr qint64 kMaxSampleAgeMs = 200;
constexpr double kDefaultPulseGain = 0.25;
constexpr int kRestartDelayMs = 2000;
// From a sound being captured to its pulse on screen: the analysis, the attack and the frames
// in flight. Sound that takes longer than this to be heard is waited for.
constexpr double kPictureSeconds = 0.065;

inline double clamp01(double v)
{
    if (!std::isfinite(v) || v <= 0.0)
        return 0.0;
    return v >= 1.0 ? 1.0 : v;
}

inline double jsonBand(const QJsonObject &obj, const QString &key, double fallback)
{
    const QJsonValue v = obj.value(key);
    if (!v.isDouble())
        return fallback;
    const double d = v.toDouble();
    return std::isfinite(d) ? clamp01(d) : fallback;
}

} // namespace

QString LoudnessTap::resolveHelperPath()
{
#if defined(Q_OS_MACOS) || defined(Q_OS_WIN)
    const QString appDir = QCoreApplication::applicationDirPath();
    const QStringList candidates = {
#ifdef Q_OS_WIN
        appDir + QStringLiteral("/yourLyricsLoudness.exe"),
#else
        // Bundled inside yourLyrics.app/Contents/Resources/vendor/loudness-tap/loudness-tap
        QDir::cleanPath(appDir + QStringLiteral("/../Resources/vendor/loudness-tap/loudness-tap")),
        // Build directory inside build/yourLyrics.app/Contents/MacOS -> repo root vendor/
        QDir::cleanPath(appDir + QStringLiteral("/../../../../vendor/loudness-tap/build/loudness-tap")),
        // Running directly from repo root
        QDir::cleanPath(QDir::currentPath() + QStringLiteral("/vendor/loudness-tap/build/loudness-tap")),
#endif
    };

    for (const QString &path : candidates) {
        const QFileInfo fi(path);
        if (fi.exists() && fi.isExecutable())
            return path;
    }
#endif
    return {};
}

bool LoudnessTap::isValidBundleId(const QString &source)
{
    if (source.isEmpty())
        return false;
    static const QRegularExpression re(QStringLiteral(R"(^[^\s.]+(\.[^\s.]+)+$)"));
    return re.match(source).hasMatch();
}

double LoudnessTap::readDefaultPulseGain()
{
    const QString raw = qEnvironmentVariable("YOURLYRICS_PULSE_GAIN");
    if (raw.isEmpty())
        return kDefaultPulseGain;
    bool ok = false;
    const double v = raw.toDouble(&ok);
    return (ok && std::isfinite(v) && v >= 0.0) ? v : kDefaultPulseGain;
}

LoudnessTap::LoudnessTap(QObject *parent)
    : QObject(parent)
    , m_helperPath(resolveHelperPath())
    , m_gain(readDefaultPulseGain())
{
    m_barsSilence.setSingleShot(true);
    m_barsSilence.setInterval(1000);
    connect(&m_barsSilence, &QTimer::timeout, this, [this]() {
        m_barsHeard = false;
        emit barsChanged();
    });
    m_clock.start();
    m_releaseTimer.setSingleShot(true);
    m_releaseTimer.setTimerType(Qt::PreciseTimer);
    connect(&m_releaseTimer, &QTimer::timeout, this, &LoudnessTap::release);
    m_restartTimer.setSingleShot(true);
    m_restartTimer.setInterval(kRestartDelayMs);
    connect(&m_restartTimer, &QTimer::timeout, this, [this]() {
#if QT_CONFIG(process)
        if (m_started && !m_stopping && !m_process) {
            m_targetBundleId = m_pendingBundleId;
            startChild();
        }
#endif
    });
}

LoudnessTap::~LoudnessTap()
{
    stop();
}

void LoudnessTap::start()
{
#ifdef Q_OS_ANDROID
    m_started = true;
    m_stopping = false;
    if (m_enabled) {
        QJniObject ctx = QNativeInterface::QAndroidApplication::context();
        if (ctx.isValid()) {
            QJniObject::callStaticMethod<jboolean>(
                "com/nurislamaibekuly/yourlyrics/AndroidLoudnessTap",
                "start",
                "(Landroid/content/Context;Z)Z",
                ctx.object(),
                static_cast<jboolean>(true));
        }
    }
    return;
#endif
    if (m_started)
        return;
    m_started = true;
    m_stopping = false;
#ifdef Q_OS_WIN
    startChild();
#else
    if (!m_pendingBundleId.isEmpty() && m_pendingBundleId != m_targetBundleId) {
        m_targetBundleId = m_pendingBundleId;
        startChild();
    }
#endif
}

void LoudnessTap::stop()
{
    m_stopping = true;
    m_started = false;
    m_restartTimer.stop();
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(
        "com/nurislamaibekuly/yourlyrics/AndroidLoudnessTap",
        "stop",
        "()V");
    m_hasSample = false;
    m_rawBands = {0.0, 0.0, 0.0, 0.0};
#endif
    stopChild();
    m_targetBundleId.clear();
}

void LoudnessTap::setTargetBundleId(const QString &bundleId)
{
    // Match loudness.js syncTarget(): ignore empty/non-bundle sources so the
    // existing tap stays warm across pause/resume cycles instead of cold-starting.
    if (!isValidBundleId(bundleId))
        return;
    m_pendingBundleId = bundleId;
    if (!m_started || m_stopping)
        return;
#if QT_CONFIG(process)
    if (bundleId == m_targetBundleId && m_process)
        return;
#endif

    m_restartTimer.stop();
    stopChild();
    m_targetBundleId = bundleId;
    startChild();
}

void LoudnessTap::setEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;
    m_enabled = enabled;
    emit enabledChanged();
#ifdef Q_OS_WIN
    if (m_started && !m_stopping) {
        if (m_enabled) {
            startChild();
        } else {
            m_restartTimer.stop();
            stopChild();
        }
    }
#endif
#ifdef Q_OS_ANDROID
    if (m_started && !m_stopping) {
        if (m_enabled) {
            QJniObject ctx = QNativeInterface::QAndroidApplication::context();
            if (ctx.isValid()) {
                QJniObject::callStaticMethod<void>(
                    "com/nurislamaibekuly/yourlyrics/AndroidLoudnessTap",
                    "requestPermissionIfNeeded",
                    "(Landroid/content/Context;Z)V",
                    ctx.object(),
                    static_cast<jboolean>(true));
                QJniObject::callStaticMethod<jboolean>(
                    "com/nurislamaibekuly/yourlyrics/AndroidLoudnessTap",
                    "start",
                    "(Landroid/content/Context;Z)Z",
                    ctx.object(),
                    static_cast<jboolean>(true));
            }
        } else {
            QJniObject::callStaticMethod<void>(
                "com/nurislamaibekuly/yourlyrics/AndroidLoudnessTap",
                "stop",
                "()V");
            m_hasSample = false;
            m_rawBands = {0.0, 0.0, 0.0, 0.0};
        }
    }
#endif
    if (!m_enabled && m_active) {
        // Let step() smoothly decay levels to zero, or keep active until settled.
        emit reactiveChanged();
    }
}

void LoudnessTap::setInputBoost(double boost)
{
    if (qFuzzyCompare(m_inputBoost, boost))
        return;
    m_inputBoost = boost;
    sendInputBoost();
}

void LoudnessTap::sendInputBoost()
{
#if defined(Q_OS_MACOS) && QT_CONFIG(process)
    if (m_process)
        m_process->write(QByteArray::number(m_inputBoost, 'f', 3) + '\n');
#endif
}

void LoudnessTap::setGain(double gain)
{
    const double clamped = std::clamp(std::isfinite(gain) ? gain : kDefaultPulseGain, 0.0, 1.0);
    if (qFuzzyCompare(m_gain + 1.0, clamped + 1.0))
        return;
    m_gain = clamped;
    emit gainChanged();
}

void LoudnessTap::stopChild()
{
    ++m_generation;
    m_stdoutBuffer.clear();
    m_waiting.clear();
    m_hasSample = false;
    m_rawBands = {0.0, 0.0, 0.0, 0.0};

#if QT_CONFIG(process)
    if (!m_process)
        return;
    QProcess *doomed = m_process;
    m_process = nullptr;
    doomed->disconnect();
    if (doomed->state() != QProcess::NotRunning) {
#ifdef Q_OS_WIN
        doomed->kill();
        doomed->waitForFinished(400);
#else
        doomed->terminate();
        if (!doomed->waitForFinished(400))
            doomed->kill();
#endif
    }
    doomed->deleteLater();
#endif
}

void LoudnessTap::startChild()
{
#if QT_CONFIG(process)
    if (m_stopping || m_process)
        return;
#ifdef Q_OS_WIN
    if (!m_enabled)
#else
    if (m_targetBundleId.isEmpty())
#endif
        return;
    if (m_helperPath.isEmpty())
        m_helperPath = resolveHelperPath();
    if (m_helperPath.isEmpty()) {
        if (!m_warnedMissing) {
            m_warnedMissing = true;
            qWarning("[loudness] Helper binary not found; backdrop pulse disabled");
        }
        return;
    }

    const quint64 spawnGen = ++m_generation;
    auto *proc = new QProcess(this);
    m_process = proc;
    proc->setProgram(m_helperPath);
#ifdef Q_OS_WIN
    proc->setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments *args) {
        args->flags |= CREATE_NO_WINDOW;
    });
#else
    proc->setArguments({m_targetBundleId});
#endif

    connect(proc, &QProcess::readyReadStandardOutput, this, &LoudnessTap::handleStdout);
    connect(proc, &QProcess::errorOccurred, this, [this, proc, spawnGen](QProcess::ProcessError error) {
        if (spawnGen != m_generation || error != QProcess::FailedToStart)
            return;
        if (m_process == proc)
            m_process = nullptr;
        proc->deleteLater();
#ifdef Q_OS_WIN
        qWarning() << "[loudness] Could not start Windows audio capture:" << proc->errorString();
        if (m_started && m_enabled && !m_stopping)
            m_restartTimer.start();
#endif
    });
    connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
            this, [this, proc, spawnGen](int exitCode, QProcess::ExitStatus status) {
        if (spawnGen != m_generation)
            return;
        if (m_process == proc)
            m_process = nullptr;
        proc->deleteLater();
        m_hasSample = false;
        m_rawBands = {0.0, 0.0, 0.0, 0.0};
        if (m_stopping || !m_started)
            return;
        if (status == QProcess::CrashExit || exitCode != 0) {
            m_targetBundleId.clear();
            m_restartTimer.start();
        }
    });

    #ifdef Q_OS_MACOS
    proc->start(QIODevice::ReadWrite);
#else
    proc->start(QIODevice::ReadOnly);
#endif
    if (m_inputBoost > 1.0)
        sendInputBoost();
#endif
}

void LoudnessTap::handleStdout()
{
#if QT_CONFIG(process)
    if (!m_process)
        return;
    m_stdoutBuffer.append(m_process->readAllStandardOutput());
    int nl = -1;
    while ((nl = m_stdoutBuffer.indexOf('\n')) >= 0) {
        const QByteArray line = m_stdoutBuffer.left(nl);
        m_stdoutBuffer.remove(0, nl + 1);
        handleLine(line);
    }
#endif
}

void LoudnessTap::handleLine(const QByteArray &line)
{
    const QByteArray trimmed = line.trimmed();
    if (trimmed.isEmpty())
        return;
    QJsonParseError err;
    const QJsonDocument doc = QJsonDocument::fromJson(trimmed, &err);
    if (err.error != QJsonParseError::NoError || !doc.isObject())
        return;

    const QJsonObject obj = doc.object();
#ifdef Q_OS_WIN
    if (obj.value(QStringLiteral("type")).toString() == QLatin1String("status")) {
        const QString state = obj.value(QStringLiteral("state")).toString();
        if (state == QLatin1String("capturing"))
            qInfo() << "[loudness] Capturing the Windows default audio output";
        else if (state == QLatin1String("error"))
            qWarning() << "[loudness] Windows audio capture failed:" << obj.value(QStringLiteral("detail")).toString()
                       << obj.value(QStringLiteral("code")).toInt();
        return;
    }
#endif
    if (obj.value(QStringLiteral("type")).toString() == QLatin1String("output")) {
        setOutputLatency(obj.value(QStringLiteral("latency")).toDouble());
        return;
    }
    if (obj.value(QStringLiteral("type")).toString() != QLatin1String("sample"))
        return;

    const double overall = jsonBand(obj, QStringLiteral("overall"),
                                    jsonBand(obj, QStringLiteral("band"), -1.0));
    if (overall < 0.0)
        return;

    Sample sample;
    sample.at = m_clock.elapsed();
    sample.bands = {jsonBand(obj, QStringLiteral("low"), overall),
                    jsonBand(obj, QStringLiteral("mid"), overall),
                    jsonBand(obj, QStringLiteral("high"), overall), overall};
    const QJsonArray bars = obj.value(QStringLiteral("bars")).toArray();
    sample.hasBars = m_barsWanted && bars.size() == 6;
    if (sample.hasBars) {
        // Quiet parts become dots, loud ones reach the top.
        for (int i = 0; i < 6; ++i)
            sample.bars[i] = float(std::pow(clamp01((bars.at(i).toDouble() - 0.30) / 0.52), 1.4));
    }
    if (m_delayMs <= 0) {
        take(sample);
        return;
    }
    // The silence of a paused player is never played. Its first sound can come before
    // word that it carries on.
    if (m_pausedAt >= 0) {
        if (overall < 0.02)
            return;
        sample.at = m_pausedAt;
    }
    m_waiting.push_back(sample);
    if (!m_releaseTimer.isActive())
        release();
}

void LoudnessTap::take(const Sample &sample)
{
    m_rawBands = sample.bands;
    m_sampleAge.restart();
    m_hasSample = true;
    if (sample.hasBars) {
        m_barsLow = {sample.bars[0], sample.bars[1], sample.bars[2]};
        m_barsHigh = {sample.bars[3], sample.bars[4], sample.bars[5]};
        m_barsHeard = true;
        m_barsSilence.start();
        emit barsChanged();
    }
    if (m_enabled && !m_active) {
        m_active = true;
        emit reactiveChanged();
    }
}

void LoudnessTap::release()
{
    m_releaseTimer.stop();
    if (m_pausedAt >= 0)
        return;
    const qint64 heard = m_clock.elapsed() - m_delayMs;
    while (!m_waiting.empty() && m_waiting.front().at <= heard) {
        const Sample sample = m_waiting.front();
        m_waiting.pop_front();
        // Of several that are due, only the last one shows.
        if (m_waiting.empty() || m_waiting.front().at > heard)
            take(sample);
    }
    if (!m_waiting.empty())
        m_releaseTimer.start(int(m_waiting.front().at - heard));
}

void LoudnessTap::setDelay(double seconds)
{
    m_playerDelay = std::isfinite(seconds) ? std::max(0.0, seconds) : 0.0;
    if (m_playerDelay <= 0.0)
        m_pausedAt = -1;
    updateDelay();
}

void LoudnessTap::setOutputLatency(double seconds)
{
    m_outputLatency = std::isfinite(seconds) ? std::max(0.0, seconds) : 0.0;
    updateDelay();
}

void LoudnessTap::updateDelay()
{
    const double wait = m_playerDelay + m_outputLatency - kPictureSeconds;
    const qint64 delay = std::clamp<qint64>(qRound64(wait * 1000.0), 0, 10000);
    if (delay == m_delayMs)
        return;
    m_delayMs = delay;
    if (delay == 0)
        m_waiting.clear();
    release();
}

void LoudnessTap::setPaused(bool paused)
{
    if (paused == (m_pausedAt >= 0) || (paused && m_playerDelay <= 0.0))
        return;
    if (paused) {
        m_pausedAt = m_clock.elapsed();
        m_releaseTimer.stop();
        return;
    }
    // What was waiting carries on from where it stopped.
    const qint64 length = m_clock.elapsed() - m_pausedAt;
    m_pausedAt = -1;
    for (Sample &sample : m_waiting)
        sample.at += length;
    release();
}

double LoudnessTap::laneLevel(double raw) const
{
    if (!m_enabled || !(raw > 0.0))
        return 0.0;
    const double energy = (raw * m_gain) / kDefaultPulseGain;
    return energy > 1.0 ? 1.0 : energy;
}

void LoudnessTap::step(double dt, bool exciting)
{
#ifdef Q_OS_ANDROID
    if (m_started && !m_stopping && m_enabled) {
        const jlong packed = QJniObject::callStaticMethod<jlong>(
            "com/nurislamaibekuly/yourlyrics/AndroidLoudnessTap",
            "pollBands",
            "()J");
        if ((packed & (1LL << 60)) != 0) {
            constexpr double inv15 = 1.0 / 32767.0;
            m_rawBands[0] = static_cast<double>((packed >> 45) & 0x7FFFLL) * inv15;
            m_rawBands[1] = static_cast<double>((packed >> 30) & 0x7FFFLL) * inv15;
            m_rawBands[2] = static_cast<double>((packed >> 15) & 0x7FFFLL) * inv15;
            m_rawBands[3] = static_cast<double>(packed & 0x7FFFLL) * inv15;
            m_sampleAge.restart();
            m_hasSample = true;
            if (!m_active) {
                m_active = true;
                emit reactiveChanged();
            }
        }
    }
#endif
    const bool fresh = m_hasSample && m_sampleAge.elapsed() <= kMaxSampleAgeMs;
    const double eLow = fresh ? laneLevel(m_rawBands[0]) : 0.0;
    const double eMid = fresh ? laneLevel(m_rawBands[1]) : 0.0;
    const double eHigh = fresh ? laneLevel(m_rawBands[2]) : 0.0;
    const double eOverall = fresh ? laneLevel(m_rawBands[3]) : 0.0;

    // amlbg lane mapping: [low, mid, overall, high]
    const std::array<double, 4> input{eLow, eMid, eOverall, eHigh};

    // amlbg SpectrumPower smoothing
    const double frames = std::max(0.0, std::isfinite(dt) ? dt : 0.0) * 60.0;
    const std::array<double, 4> decay{
        std::pow(1.0 - 1.0 / 50.0, frames),
        std::pow(1.0 - 1.0 / 100.0, frames),
        std::pow(1.0 - 1.0 / 1000.0, frames),
        0.0,
    };
    for (int i = 0; i < 4; ++i)
        m_levels[i] = std::max(m_levels[i] * decay[i], clamp01(input[i]));

    // Up at once with a beat, down gently after it.
    const double rise = 1.0 - std::pow(0.15, frames);
    const double fall = 1.0 - std::pow(0.5, frames);
    double maxSmoothed = 0.0;
    for (int i = 0; i < 4; ++i) {
        const double off = m_levels[i] - m_smoothed[i];
        m_smoothed[i] += off * (off > 0.0 ? rise : fall);
        if (m_smoothed[i] < 1e-5 && m_levels[i] < 1e-5) {
            m_smoothed[i] = 0.0;
            m_levels[i] = 0.0;
        }
        maxSmoothed = std::max(maxSmoothed, m_smoothed[i]);
    }

    // Exact SpectrumPower.power(exciting ? 1 : 0.2) quintic smoothstep
    const double intensity = exciting ? 1.0 : 0.2;
    std::array<double, 4> power{};
    for (int i = 0; i < 4; ++i) {
        const double x = clamp01(m_smoothed[i] * intensity);
        power[i] = x * x * x * (x * (x * 6.0 - 15.0) + 10.0);
    }

    // Exact amlbg reactive outputs (models.js spectrumScale + backdrop.js _drawRotate)
    const double m = power[0] + (power[1] - power[0]) * 0.1;
    const double nextScale = 1.0 + m * m * 0.33;
    const double nextContrast = 1.0 + power[0] * 0.076;
    const double nextSatBoost = power[2] * 0.166;
    const bool nextActive = fresh || maxSmoothed > 1e-4;

    if (nextActive != m_active
        || std::abs(nextScale - m_spectrumScale) > 1e-4
        || std::abs(nextContrast - m_contrastBoost) > 1e-4
        || std::abs(nextSatBoost - m_saturationBoost) > 1e-4
        || std::abs(eLow - m_low) > 1e-3
        || std::abs(eMid - m_mid) > 1e-3) {
        m_low = eLow;
        m_mid = eMid;
        m_active = nextActive;
        m_spectrumScale = nextScale;
        m_contrastBoost = nextContrast;
        m_saturationBoost = nextSatBoost;
        emit reactiveChanged();
    }

}
