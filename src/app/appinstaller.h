#pragma once

#include <QObject>
#include <QString>
#include <QStringList>
#include <QTimer>

#include <atomic>
#include <memory>

// The first-run installer. When the desktop app is opened from somewhere other
// than its install location (the Downloads folder, an unzipped archive), it
// shows the installer window before the player: drag the icon into the folder
// and the whole app is copied into place, given its shortcuts and relaunched
// from there. The window is QML, so it looks the same on every platform.
//
//   macOS    /Applications/yourLyrics.app (~/Applications when not writable)
//   Windows  %LOCALAPPDATA%\Programs\yourLyrics + Start menu entry, optional
//            desktop shortcut, and an Apps & features entry that runs
//            `yourLyrics.exe --uninstall`
//   Linux    ~/.local/share/yourLyrics + an app menu entry and icon
class AppInstaller final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString mode READ mode CONSTANT)
    Q_PROPERTY(QString platform READ platform CONSTANT)
    Q_PROPERTY(QString folderName READ folderName CONSTANT)
    Q_PROPERTY(QString targetDisplayPath READ targetDisplayPath CONSTANT)
    Q_PROPERTY(bool replacing READ replacing CONSTANT)
    Q_PROPERTY(bool canAddDesktopShortcut READ canAddDesktopShortcut CONSTANT)
    Q_PROPERTY(bool desktopShortcut READ desktopShortcut WRITE setDesktopShortcut NOTIFY changed)
    Q_PROPERTY(int state READ state NOTIFY changed)
    Q_PROPERTY(double progress READ progress NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    enum State { Ready = 0, Working = 1, Done = 2, Failed = 3 };
    Q_ENUM(State)
    enum class Outcome { Continue, Quit };

    // Decide from the command line whether the installer runs at all.
    static bool wantsUninstall(const QStringList &arguments);
    static bool shouldOfferInstall(const QStringList &arguments);

    explicit AppInstaller(bool uninstall, QObject *parent = nullptr);
    ~AppInstaller() override;

    QString mode() const { return m_uninstall ? QStringLiteral("uninstall") : QStringLiteral("install"); }
    QString platform() const;
    QString folderName() const;
    QString targetDisplayPath() const;
    bool replacing() const;
    bool canAddDesktopShortcut() const;
    bool desktopShortcut() const { return m_desktopShortcut; }
    void setDesktopShortcut(bool value);
    int state() const { return m_state; }
    double progress() const { return m_progress; }
    QString error() const { return m_error; }

    Outcome outcome() const { return m_outcome; }

    Q_INVOKABLE void install();
    Q_INVOKABLE void uninstall();
    // Starts the installed copy and closes this one.
    Q_INVOKABLE void openInstalled();
    // Opens the player from where it is and stops asking for this location.
    Q_INVOKABLE void skip();
    Q_INVOKABLE void quit();

signals:
    void changed();
    void finished();

private:
    static QString sourceRoot();
    static QString targetRoot();
    static QString installedExecutable(const QString &root);

    void finish(Outcome outcome);
    void setFailed(const QString &message);

    bool m_uninstall = false;
    bool m_desktopShortcut = true;
    int m_state = Ready;
    double m_progress = 0.0;
    QString m_error;
    Outcome m_outcome = Outcome::Quit;

    QTimer m_progressTimer;
    std::shared_ptr<std::atomic<qint64>> m_copied;
    qint64 m_total = 0;
};
