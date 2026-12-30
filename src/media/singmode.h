#pragma once

#include <QElapsedTimer>
#include <QObject>
#if QT_CONFIG(process)
#include <QProcess>
#endif
#include <QString>
#include <QTimer>

// Turns the singer, or everything but the singer, down in the now-playing app (macOS 14.2+, Windows 10 2004+). The
// audio work happens in a bundled helper (vendor/sing-mode, vendor/windows-sing); stopping it gives the player its own sound back.
class SingMode final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    // Turns the music down instead of the singer.
    Q_PROPERTY(bool vocalsOnly READ vocalsOnly WRITE setVocalsOnly NOTIFY vocalsOnlyChanged)
    // How much is left of the part being turned down; 1 leaves the song as recorded.
    Q_PROPERTY(double level READ level WRITE setLevel NOTIFY levelChanged)
    // Seconds the sound runs behind the player right now, for the lyrics.
    Q_PROPERTY(double delay READ delay NOTIFY delayChanged)
    // AutoMix blends one song into the next. It runs in the same helper, on macOS only.
    Q_PROPERTY(bool mixAvailable READ mixAvailable CONSTANT)
    // "mixing" during a blend, else empty.
    Q_PROPERTY(QString mixState READ mixState NOTIFY mixStateChanged)

public:
    explicit SingMode(QObject *parent = nullptr);
    ~SingMode() override;

    bool available() const { return !m_helperPath.isEmpty(); }
    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);
    bool vocalsOnly() const { return m_vocalsOnly; }
    void setVocalsOnly(bool vocalsOnly);
    double level() const { return m_vocalsOnly ? m_music : m_vocals; }
    void setLevel(double level);
    Q_INVOKABLE void resetLevel();
    double delay() const { return m_delay; }
    bool mixAvailable() const;
    QString mixState() const { return m_mixState; }
    void setAutoMix(bool autoMix);
    // What the player is doing now, so AutoMix knows when a song ran out or was skipped.
    void follow(const QString &title, const QString &artist, const QString &album,
                double duration, double position, bool playing);
    // On macOS the helper turns Spotify or Apple Music itself down; others hearing it need this much more.
    double boost() const { return m_boost; }

    void setTargetBundleId(const QString &bundleId);
    // Where the helper finds its voice model, on the systems that need one.
    void setModelFolder(const QString &folder) { m_modelFolder = folder; }

signals:
    void enabledChanged();
    void vocalsOnlyChanged();
    void levelChanged();
    void delayChanged();
    void mixStateChanged();
    // True from the player moving on until the listener hears it.
    void heldChanged(bool held);
    // AutoMix keeps the sound it has waiting while paused, and drops it to jump ahead.
    void soundPaused(bool paused);
    void soundJumped();
    void boostChanged();
    // It could not run and switched itself off.
    void failed();
    // The player is playing, but macOS lets nothing through: a missing permission.
    void unheard();

private:
    static constexpr double kDefaultVocals = 0.2;
    static constexpr double kDefaultMusic = 0.0;

    bool wanted() const { return m_enabled || (m_autoMix && !m_mixFailed); }
    void send(const QByteArray &line);
    void startHelper();
    QByteArray balance() const;
    void sendBalance();
    void stopHelper();
    void readStatus();
    void restorePlayer();
    void setDelay(double delay);
    void setBoost(double boost);
    void setMixState(const QString &state);

#if QT_CONFIG(process)
    QProcess *m_process = nullptr;
#endif
    QString m_helperPath;
    QString m_target;
    QString m_modelFolder;
    bool m_enabled = false;
    bool m_autoMix = false;
    bool m_mixFailed = false; // until the setting is switched again
    // The player as it was last seen.
    QString m_song;
    QString m_album;
    double m_duration = 0.0;
    double m_position = 0.0;
    bool m_playing = false;
    QElapsedTimer m_seen;
    QElapsedTimer m_changed; // since the last change of song
    QTimer m_pause;
    QString m_mixState;
    int m_songsSent = 0; // to this helper
    bool m_vocalsOnly = false;
    double m_vocals = kDefaultVocals;
    double m_music = kDefaultMusic;
    double m_delay = 0.0;
    double m_boost = 1.0;
};
