#include "systemvolume.h"

#include <QProcess>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QStandardPaths>

#include <algorithm>
#include <cmath>
#include <functional>

namespace {

constexpr int kPollMs = 1000;
constexpr int kRestartMs = 5000;
constexpr int kPulseFull = 65536; // PA_VOLUME_NORM, 100%

// Through pactl, which works for both PulseAudio and PipeWire, or PipeWire's own wpctl
// where that is missing. Without either there is no volume to change.
class LinuxVolume final : public VolumeDevice
{
public:
    explicit LinuxVolume(SystemVolume *owner)
        : m_owner(owner)
        , m_pactl(QStandardPaths::findExecutable(QStringLiteral("pactl")))
        , m_wpctl(m_pactl.isEmpty() ? QStandardPaths::findExecutable(QStringLiteral("wpctl")) : QString())
    {
        m_soon.setSingleShot(true);
        m_soon.setInterval(60);
        connect(&m_soon, &QTimer::timeout, this, [this]() { read(); });
        if (!m_pactl.isEmpty()) {
            m_restart.setSingleShot(true);
            m_restart.setInterval(kRestartMs);
            connect(&m_restart, &QTimer::timeout, this, [this]() { listen(); });
            connect(&m_events, &QProcess::readyReadStandardOutput, this, [this]() {
                while (m_events.canReadLine()) {
                    const QByteArray line = m_events.readLine();
                    // The volume, or which device is the default. Apps' own streams don't matter.
                    if (line.contains(" on sink #") || line.contains(" on server"))
                        m_soon.start();
                }
            });
            connect(&m_events, &QProcess::stateChanged, this, [this](QProcess::ProcessState state) {
                if (state == QProcess::NotRunning)
                    m_restart.start();
            });
            prepare(m_events);
            listen();
        } else if (!m_wpctl.isEmpty()) {
            connect(&m_poll, &QTimer::timeout, this, [this]() { read(); });
            m_poll.start(kPollMs);
        }
    }

    ~LinuxVolume() override
    {
        m_events.disconnect(this);
        m_events.kill();
        m_events.waitForFinished(500);
    }

    void read() override
    {
        if (m_reading || m_setting) {
            m_readAgain = true;
            return;
        }
        if (!m_pactl.isEmpty()) {
            m_reading = true;
            run(m_pactl, {QStringLiteral("get-sink-volume"), QStringLiteral("@DEFAULT_SINK@")},
                [this](bool ok, const QString &volume) {
                    if (!ok) {
                        done(-1.0, false);
                        return;
                    }
                    run(m_pactl, {QStringLiteral("get-sink-mute"), QStringLiteral("@DEFAULT_SINK@")},
                        [this, volume](bool, const QString &mute) {
                            // One percentage for each channel; the slider shows the loudest.
                            static const QRegularExpression percent(QStringLiteral("(\\d+)\\s*/\\s*\\d+%"));
                            int loudest = -1;
                            for (auto it = percent.globalMatch(volume); it.hasNext();)
                                loudest = std::max(loudest, it.next().captured(1).toInt());
                            done(loudest < 0 ? -1.0 : double(loudest) / kPulseFull, mute.contains(QLatin1String("yes")));
                        });
                });
        } else if (!m_wpctl.isEmpty()) {
            m_reading = true;
            run(m_wpctl, {QStringLiteral("get-volume"), QStringLiteral("@DEFAULT_AUDIO_SINK@")},
                [this](bool ok, const QString &text) {
                    static const QRegularExpression number(QStringLiteral("Volume:\\s*([0-9.]+)"));
                    const auto match = number.match(text);
                    done(ok && match.hasMatch() ? match.captured(1).toDouble() : -1.0,
                         text.contains(QLatin1String("MUTED")));
                });
        }
    }

    void set(double fraction) override
    {
        m_goal = fraction;
        m_stale = m_reading;
        if (!m_setting)
            applyGoal();
    }

private:
    static void prepare(QProcess &process)
    {
        QProcessEnvironment environment = QProcessEnvironment::systemEnvironment();
        environment.insert(QStringLiteral("LC_ALL"), QStringLiteral("C"));
        process.setProcessEnvironment(environment);
    }

    void listen()
    {
        m_events.start(m_pactl, {QStringLiteral("subscribe")}, QIODevice::ReadOnly);
        // The sound server may just have come back.
        m_soon.start();
    }

    void run(const QString &program, const QStringList &arguments, std::function<void(bool, const QString &)> then)
    {
        auto *process = new QProcess(this);
        prepare(*process);
        connect(process, &QProcess::finished, this, [process, then](int code, QProcess::ExitStatus status) {
            process->deleteLater();
            then(status == QProcess::NormalExit && code == 0, QString::fromUtf8(process->readAllStandardOutput()));
        });
        connect(process, &QProcess::errorOccurred, this, [process, then](QProcess::ProcessError error) {
            // Every other error is followed by finished.
            if (error != QProcess::FailedToStart)
                return;
            process->deleteLater();
            then(false, QString());
        });
        process->start(program, arguments, QIODevice::ReadOnly);
    }

    void done(double level, bool muted)
    {
        m_reading = false;
        // Asked before the last change, so it may be the volume from before it.
        if (m_stale) {
            m_stale = false;
            m_readAgain = true;
        } else {
            m_muted = muted;
            m_owner->report(level >= 0.0, muted ? 0.0 : level);
        }
        readAgain();
    }

    void readAgain()
    {
        if (!m_readAgain || m_reading || m_setting)
            return;
        m_readAgain = false;
        read();
    }

    // One at a time and always the latest: a slider asks for far more than there are processes to spare.
    void applyGoal()
    {
        const double goal = m_goal;
        m_goal = -1.0;
        m_setting = true;
        const bool pulse = !m_pactl.isEmpty();
        const QString program = pulse ? m_pactl : m_wpctl;
        const QString sink = pulse ? QStringLiteral("@DEFAULT_SINK@") : QStringLiteral("@DEFAULT_AUDIO_SINK@");
        const auto next = [this](bool, const QString &) {
            m_setting = false;
            if (m_goal >= 0.0)
                applyGoal();
            else
                readAgain();
        };
        run(program,
            {pulse ? QStringLiteral("set-sink-volume") : QStringLiteral("set-volume"), sink,
             pulse ? QString::number(int(std::lround(goal * kPulseFull))) : QString::number(goal, 'f', 3)},
            [this, goal, pulse, program, sink, next](bool, const QString &) {
                if (goal <= 0.0 || !m_muted) {
                    next(true, QString());
                    return;
                }
                m_muted = false;
                run(program, {pulse ? QStringLiteral("set-sink-mute") : QStringLiteral("set-mute"), sink, QStringLiteral("0")}, next);
            });
    }

    SystemVolume *m_owner;
    const QString m_pactl;
    const QString m_wpctl;
    QProcess m_events;
    QTimer m_restart;
    QTimer m_soon;
    QTimer m_poll;
    double m_goal = -1.0;
    bool m_setting = false;
    bool m_reading = false;
    bool m_readAgain = false;
    bool m_stale = false; // the read under way began before a change
    bool m_muted = false;
};

} // namespace

VolumeDevice *VolumeDevice::create(SystemVolume *owner)
{
    return new LinuxVolume(owner);
}
