#pragma once

#include <QObject>
#include <QPoint>
#include <QRectF>
#include <QWindow>

// Pins a window behind the desktop icons so it acts as a live wallpaper.
//   macOS:   desktop window level, on every Space, click-through
//   Windows: reparented into Explorer's wallpaper layer (WorkerW / Progman)
//   X11:     _NET_WM_WINDOW_TYPE_DESKTOP, sticky, skips taskbar/pager
//   Wayland: wlr-layer-shell background layer (needs LayerShellQt 6)
class WallpaperHost final : public QObject {
    Q_OBJECT
    Q_PROPERTY(bool supported READ supported CONSTANT)
    // Whether pointer() works outside the app's own windows.
    // Whether the system can blur what is behind a floating window.
    Q_PROPERTY(bool hasGlass READ hasGlass CONSTANT)
    Q_PROPERTY(bool canSeePointer READ canSeePointer CONSTANT)
public:
    using QObject::QObject;

    bool supported() const;
    bool canSeePointer() const;
    bool hasGlass() const;

    // Creates the native window, pins it to the desktop and shows it.
    Q_INVOKABLE void show(QWindow *window);
    // Re-fits a pinned window after its screen geometry changed.
    Q_INVOKABLE void reposition(QWindow *window);
    // Unpins the window before it is destroyed and restores the real wallpaper.
    Q_INVOKABLE void release(QWindow *window);
    // True when other windows hide the whole wallpaper, so drawing can stop.
    Q_INVOKABLE bool isCovered(QWindow *window) const;

    // The opposite: lyrics above every other window, full screen ones as well.
    Q_INVOKABLE void showFloating(QWindow *window);
    Q_INVOKABLE void moveFloating(QWindow *window, int x, int y);
    Q_INVOKABLE QPoint pointer() const;
    Q_INVOKABLE void setGlass(QWindow *window, const QRectF &box, double radius, double opacity, bool light);
    Q_INVOKABLE void letClicksThrough(QWindow *window, bool through);
};
