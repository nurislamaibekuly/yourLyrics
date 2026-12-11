#pragma once

#include <QObject>
#include <QSizeF>
#include <QWindow>

// Shows a small Qt Quick window on top of the macOS lock screen.
//
// The QWindow's view is embedded in a borderless NSPanel that also holds an
// NSVisualEffectView, so the system blurs whatever is behind the widget (the
// lock screen wallpaper). The panel is moved into a SkyLight space with an
// absolute level above the lock screen, the same trick lock screen widget
// apps use. Everything here is a no-op on other platforms.
class LockScreenHost final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool supported READ supported CONSTANT)
    Q_PROPERTY(bool locked READ locked NOTIFY lockedChanged)
    Q_PROPERTY(bool preview READ preview CONSTANT)
    // Primary screen size in points, and where the card's bottom edge sits
    // (fraction of the screen height from the top).
    Q_PROPERTY(QSizeF screenSize READ screenSize CONSTANT)
    Q_PROPERTY(qreal cardBottom READ cardBottom CONSTANT)
public:
    explicit LockScreenHost(QObject *parent = nullptr);
    ~LockScreenHost() override;

    bool supported() const;
    bool locked() const { return m_locked; }
    // YOURLYRICS_LOCKSCREEN_PREVIEW=1 shows the widget while unlocked too.
    bool preview() const { return m_preview; }
    QSizeF screenSize() const;
    qreal cardBottom() const { return 0.79; }

    // Moves the window into the lock screen panel. cornerRadius rounds the blur.
    Q_INVOKABLE void attach(QWindow *window, qreal cornerRadius);
    // Like attach(), but a full-screen, unblurred panel just below the card
    // (for the expanded artwork view).
    Q_INVOKABLE void attachStage(QWindow *window);
    // Shows or hides the panel.
    Q_INVOKABLE void setShown(QWindow *window, bool shown);
    // Re-fits the panel after the window's size changed.
    Q_INVOKABLE void reposition(QWindow *window);
    Q_INVOKABLE void detach(QWindow *window);

    // Called from the native lock/unlock observers.
    void setLocked(bool locked);

signals:
    void lockedChanged();

private:
    bool m_locked = false;
    bool m_preview = false;
    void *m_observers = nullptr;
};
