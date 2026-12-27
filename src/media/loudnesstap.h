#pragma once

#include <QElapsedTimer>
#include <QObject>
#if QT_CONFIG(process)
#include <QProcess>
#endif
#include <QString>
#include <QTimer>
#include <QVector3D>

#include <array>

// Feeds platform audio levels into the backdrop's zoom, contrast, and saturation.
// macOS captures the selected player's audio. Windows captures the default output.
class LoudnessTap final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(double gain READ gain WRITE setGain NOTIFY gainChanged)
    Q_PROPERTY(bool active READ active NOTIFY reactiveChanged)
    Q_PROPERTY(double spectrumScale READ spectrumScale NOTIFY reactiveChanged)
    Q_PROPERTY(double contrastBoost READ contrastBoost NOTIFY reactiveChanged)
    Q_PROPERTY(double saturationBoost READ saturationBoost NOTIFY reactiveChanged)
    // Bass and mids, 0..1, for the tvOS backdrop.
    Q_PROPERTY(double low READ low NOTIFY reactiveChanged)
    Q_PROPERTY(double mid READ mid NOTIFY reactiveChanged)
    // Six levels for the little waveform, bass first. Only kept up to date while wanted.
    Q_PROPERTY(bool barsWanted MEMBER m_barsWanted NOTIFY barsChanged)
    Q_PROPERTY(bool barsHeard READ barsHeard NOTIFY barsChanged)
    Q_PROPERTY(QVector3D barsLow MEMBER m_barsLow NOTIFY barsChanged)
    Q_PROPERTY(QVector3D barsHigh MEMBER m_barsHigh NOTIFY barsChanged)

public:
    explicit LoudnessTap(QObject *parent = nullptr);
    ~LoudnessTap() override;

    static QString resolveHelperPath();

    void start();
    void stop();
    void setTargetBundleId(const QString &bundleId);

    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);

    double gain() const { return m_gain; }
    void setGain(double gain);
    // Makes up for a player that Sing mode has turned down (macOS).
    void setInputBoost(double boost);

    bool active() const { return m_active; }
    double spectrumScale() const { return m_spectrumScale; }
    double contrastBoost() const { return m_contrastBoost; }
    double saturationBoost() const { return m_saturationBoost; }
    bool barsHeard() const { return m_barsHeard; }
    double low() const { return m_low; }
    double mid() const { return m_mid; }

    // Advance amlbg's SpectrumPower filter by dt seconds (called from Backdrop FrameAnimation).
    Q_INVOKABLE void step(double dt, bool exciting);

signals:
    void enabledChanged();
    void gainChanged();
    void reactiveChanged();
    void barsChanged();

private:
    static bool isValidBundleId(const QString &source);
    static double readDefaultPulseGain();

    void startChild();
    void stopChild();
    void sendInputBoost();
    void handleStdout();
    void handleLine(const QByteArray &line);
    double laneLevel(double raw) const;

#if QT_CONFIG(process)
    QProcess *m_process = nullptr;
#endif
    QByteArray m_stdoutBuffer;
    QTimer m_restartTimer;

    QString m_helperPath;
    QString m_targetBundleId;
    QString m_pendingBundleId;
    quint64 m_generation = 0;
    bool m_started = false;
    bool m_stopping = false;
    bool m_warnedMissing = false;

    bool m_enabled = true;
    double m_gain = 0.25;
    double m_inputBoost = 1.0;

    // Raw 0..1 bands from loudness-tap + freshness timer (200 ms window).
    std::array<double, 4> m_rawBands{0.0, 0.0, 0.0, 0.0}; // low, mid, high, overall
    QElapsedTimer m_sampleAge;
    bool m_hasSample = false;

    // amlbg SpectrumPower state.
    std::array<double, 4> m_levels{0.0, 0.0, 0.0, 0.0};
    std::array<double, 4> m_smoothed{0.0, 0.0, 0.0, 0.0};

    bool m_barsWanted = false;
    bool m_barsHeard = false;
    QVector3D m_barsLow;
    QVector3D m_barsHigh;
    QTimer m_barsSilence;

    bool m_active = false;
    double m_low = 0.0;
    double m_mid = 0.0;
    double m_spectrumScale = 1.0;
    double m_contrastBoost = 1.0;
    double m_saturationBoost = 0.0;
};
