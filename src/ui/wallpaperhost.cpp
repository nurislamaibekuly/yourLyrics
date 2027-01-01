#include "ui/wallpaperhost.h"

#include <QCursor>
#include <QGuiApplication>
#include <QScreen>

#if defined(Q_OS_MACOS)
void wallpaperMacAttach(QWindow *window);
bool wallpaperMacCovered(QWindow *window);
void floatingMacAttach(QWindow *window);
void floatingMacGlass(QWindow *window, const QRectF &box, double radius, double opacity, bool light);
void floatingMacClickThrough(QWindow *window, bool through);
#endif

#if defined(Q_OS_WIN)
#include <windows.h>
#endif

#if defined(YOURLYRICS_HAVE_XCB)
#include <QtGui/qguiapplication_platform.h>
#include <xcb/xcb.h>
#include <cstdlib>
#include <cstring>
#endif

#if defined(YOURLYRICS_HAVE_LAYERSHELLQT)
#include <LayerShellQt/Window>
#endif

namespace {

bool isWayland() { return QGuiApplication::platformName().startsWith(QLatin1String("wayland")); }
bool isX11() { return QGuiApplication::platformName() == QLatin1String("xcb"); }

#if defined(Q_OS_WIN)
// Finds the window that sits between the wallpaper and the desktop icons.
// Returns the parent to use, and in *insertAfter the sibling to sit below
// (only on Windows 11 24H2+, where the icon view lives inside Progman).
HWND findWallpaperParent(HWND *insertAfter)
{
    *insertAfter = nullptr;
    HWND progman = FindWindowW(L"Progman", nullptr);
    if (!progman)
        return nullptr;
    // Ask Explorer to split the desktop into wallpaper and icon layers.
    DWORD_PTR result = 0;
    SendMessageTimeoutW(progman, 0x052C, 0xD, 0x1, SMTO_NORMAL, 1000, &result);
    SendMessageTimeoutW(progman, 0x052C, 0, 0, SMTO_NORMAL, 1000, &result);

    // Before 24H2: a top-level WorkerW right after the one holding the icons.
    HWND workerw = nullptr;
    EnumWindows([](HWND top, LPARAM out) -> BOOL {
        if (FindWindowExW(top, nullptr, L"SHELLDLL_DefView", nullptr))
            *reinterpret_cast<HWND *>(out) = FindWindowExW(nullptr, top, L"WorkerW", nullptr);
        return TRUE;
    }, reinterpret_cast<LPARAM>(&workerw));
    if (workerw)
        return workerw;

    // 24H2+: icons and wallpaper WorkerW are both children of Progman.
    HWND defView = FindWindowExW(progman, nullptr, L"SHELLDLL_DefView", nullptr);
    if (defView) {
        *insertAfter = defView;
        return progman;
    }
    return nullptr;
}

void fitToScreen(QWindow *window)
{
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    HWND parent = GetParent(hwnd);
    if (!parent || !window->screen())
        return;
    HMONITOR mon = nullptr;
    // Match the Qt screen to its monitor by device name.
    struct Ctx { QString name; HMONITOR found; } ctx { window->screen()->name(), nullptr };
    EnumDisplayMonitors(nullptr, nullptr, [](HMONITOR m, HDC, LPRECT, LPARAM lp) -> BOOL {
        auto *c = reinterpret_cast<Ctx *>(lp);
        MONITORINFOEXW info {};
        info.cbSize = sizeof(info);
        if (GetMonitorInfoW(m, &info) && QString::fromWCharArray(info.szDevice) == c->name) {
            c->found = m;
            return FALSE;
        }
        return TRUE;
    }, reinterpret_cast<LPARAM>(&ctx));
    mon = ctx.found ? ctx.found : MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    MONITORINFO info {};
    info.cbSize = sizeof(info);
    if (!GetMonitorInfoW(mon, &info))
        return;
    RECT r = info.rcMonitor;
    MapWindowPoints(HWND_DESKTOP, parent, reinterpret_cast<POINT *>(&r), 2);
    SetWindowPos(hwnd, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top,
                 SWP_NOZORDER | SWP_NOACTIVATE | SWP_SHOWWINDOW);
}
#endif

#if defined(YOURLYRICS_HAVE_XCB)
xcb_atom_t internAtom(xcb_connection_t *c, const char *name)
{
    auto cookie = xcb_intern_atom(c, 0, uint16_t(std::strlen(name)), name);
    auto *reply = xcb_intern_atom_reply(c, cookie, nullptr);
    const xcb_atom_t atom = reply ? reply->atom : XCB_ATOM_NONE;
    std::free(reply);
    return atom;
}

xcb_connection_t *xcbConnection()
{
    auto *x11 = qGuiApp->nativeInterface<QNativeInterface::QX11Application>();
    return x11 ? x11->connection() : nullptr;
}

void addNetWmState(xcb_connection_t *c, xcb_window_t id, xcb_atom_t a, xcb_atom_t b)
{
    xcb_client_message_event_t ev {};
    ev.response_type = XCB_CLIENT_MESSAGE;
    ev.format = 32;
    ev.window = id;
    ev.type = internAtom(c, "_NET_WM_STATE");
    ev.data.data32[0] = 1; // _NET_WM_STATE_ADD
    ev.data.data32[1] = a;
    ev.data.data32[2] = b;
    ev.data.data32[3] = 1; // normal application
    const xcb_window_t root = xcb_setup_roots_iterator(xcb_get_setup(c)).data->root;
    xcb_send_event(c, 0, root,
                   XCB_EVENT_MASK_SUBSTRUCTURE_REDIRECT | XCB_EVENT_MASK_SUBSTRUCTURE_NOTIFY,
                   reinterpret_cast<const char *>(&ev));
}
#endif

} // namespace

bool WallpaperHost::supported() const
{
#if defined(Q_OS_MACOS) || defined(Q_OS_WIN)
    return true;
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
# if defined(YOURLYRICS_HAVE_LAYERSHELLQT)
    if (isWayland())
        return true;
# endif
# if defined(YOURLYRICS_HAVE_XCB)
    if (isX11())
        return true;
# endif
    return false;
#else
    return false;
#endif
}

void WallpaperHost::show(QWindow *window)
{
    if (!window || !supported())
        return;

#if defined(YOURLYRICS_HAVE_LAYERSHELLQT)
    if (isWayland()) {
        // Must be set up before the native surface exists.
        auto *layer = LayerShellQt::Window::get(window);
        layer->setLayer(LayerShellQt::Window::LayerBackground);
        layer->setAnchors(LayerShellQt::Window::Anchors(
            LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorBottom
            | LayerShellQt::Window::AnchorLeft | LayerShellQt::Window::AnchorRight));
        layer->setExclusiveZone(-1);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        layer->setScope(QStringLiteral("yourlyrics-wallpaper"));
    }
#endif

    window->create();

#if defined(YOURLYRICS_HAVE_XCB)
    if (isX11()) {
        if (auto *c = xcbConnection()) {
            // Qt writes the window type in create() and leaves it alone on show().
            const xcb_atom_t desktop = internAtom(c, "_NET_WM_WINDOW_TYPE_DESKTOP");
            xcb_change_property(c, XCB_PROP_MODE_REPLACE, xcb_window_t(window->winId()),
                                internAtom(c, "_NET_WM_WINDOW_TYPE"), XCB_ATOM_ATOM, 32, 1, &desktop);
            xcb_flush(c);
        }
    }
#endif

#if defined(Q_OS_WIN)
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    HWND insertAfter = nullptr;
    if (HWND parent = findWallpaperParent(&insertAfter)) {
        LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
        style = (style & ~(WS_POPUP | WS_CAPTION | WS_THICKFRAME)) | WS_CHILD;
        SetWindowLongPtrW(hwnd, GWL_STYLE, style);
        if (insertAfter) {
            // Progman composes its children, so ours has to be layered to show up.
            SetWindowLongPtrW(hwnd, GWL_EXSTYLE, GetWindowLongPtrW(hwnd, GWL_EXSTYLE) | WS_EX_LAYERED);
            SetLayeredWindowAttributes(hwnd, 0, 255, LWA_ALPHA);
        }
        SetParent(hwnd, parent);
        if (insertAfter)
            SetWindowPos(hwnd, insertAfter, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
#endif

    window->show();

#if defined(Q_OS_MACOS)
    // After show(), so Qt does not put the normal level back.
    wallpaperMacAttach(window);
#elif defined(Q_OS_WIN)
    fitToScreen(window);
#endif

#if defined(YOURLYRICS_HAVE_XCB)
    if (isX11()) {
        // show() rewrites _NET_WM_STATE, so ask the window manager afterwards.
        if (auto *c = xcbConnection()) {
            const xcb_window_t id = xcb_window_t(window->winId());
            addNetWmState(c, id, internAtom(c, "_NET_WM_STATE_STICKY"), internAtom(c, "_NET_WM_STATE_BELOW"));
            addNetWmState(c, id, internAtom(c, "_NET_WM_STATE_SKIP_TASKBAR"), internAtom(c, "_NET_WM_STATE_SKIP_PAGER"));
            xcb_flush(c);
        }
    }
#endif
}

void WallpaperHost::reposition(QWindow *window)
{
#if defined(Q_OS_WIN)
    if (window && window->handle())
        fitToScreen(window);
#else
    Q_UNUSED(window);
#endif
}

void WallpaperHost::release(QWindow *window)
{
#if defined(Q_OS_WIN)
    if (!window || !window->handle())
        return;
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    ShowWindow(hwnd, SW_HIDE);
    SetParent(hwnd, nullptr);
    // Explorer can keep showing our last frame; re-apply the real wallpaper.
    wchar_t path[MAX_PATH] {};
    if (SystemParametersInfoW(SPI_GETDESKWALLPAPER, MAX_PATH, path, 0))
        SystemParametersInfoW(SPI_SETDESKWALLPAPER, 0, path, SPIF_SENDCHANGE);
#else
    Q_UNUSED(window);
#endif
}

bool WallpaperHost::isCovered(QWindow *window) const
{
    if (!window || !window->handle())
        return false;
#if defined(Q_OS_MACOS)
    return wallpaperMacCovered(window);
#elif defined(Q_OS_WIN)
    HWND fg = GetForegroundWindow();
    if (!fg || IsIconic(fg))
        return false;
    wchar_t cls[64] {};
    GetClassNameW(fg, cls, 64);
    const QString name = QString::fromWCharArray(cls);
    if (name == QLatin1String("Progman") || name == QLatin1String("WorkerW")
        || name == QLatin1String("Shell_TrayWnd"))
        return false;
    HWND ours = reinterpret_cast<HWND>(window->winId());
    HMONITOR mon = MonitorFromWindow(ours, MONITOR_DEFAULTTONEAREST);
    if (MonitorFromWindow(fg, MONITOR_DEFAULTTONEAREST) != mon)
        return false;
    if (IsZoomed(fg))
        return true;
    MONITORINFO info {};
    info.cbSize = sizeof(info);
    RECT r {};
    if (!GetMonitorInfoW(mon, &info) || !GetWindowRect(fg, &r))
        return false;
    return r.left <= info.rcMonitor.left && r.top <= info.rcMonitor.top
        && r.right >= info.rcMonitor.right && r.bottom >= info.rcMonitor.bottom;
#else
    return false;
#endif
}

void WallpaperHost::showFloating(QWindow *window)
{
    if (!window || !supported())
        return;
#if defined(YOURLYRICS_HAVE_LAYERSHELLQT)
    if (isWayland()) {
        // Wayland has no windows on top; the overlay layer is above full screen ones too.
        auto *layer = LayerShellQt::Window::get(window);
        layer->setLayer(LayerShellQt::Window::LayerOverlay);
        layer->setAnchors(LayerShellQt::Window::Anchors(
            LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorLeft));
        layer->setExclusiveZone(-1);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
        layer->setScope(QStringLiteral("yourlyrics-floating"));
    }
#endif
    window->show();
#if defined(Q_OS_MACOS)
    // After show(), so Qt does not put the normal level back.
    floatingMacAttach(window);
#endif
#if defined(YOURLYRICS_HAVE_XCB)
    if (isX11()) {
        if (auto *c = xcbConnection()) {
            addNetWmState(c, xcb_window_t(window->winId()), internAtom(c, "_NET_WM_STATE_STICKY"),
                          internAtom(c, "_NET_WM_STATE_ABOVE"));
            xcb_flush(c);
        }
    }
#endif
}

void WallpaperHost::moveFloating(QWindow *window, int x, int y)
{
    if (!window)
        return;
#if defined(YOURLYRICS_HAVE_LAYERSHELLQT)
    if (isWayland()) {
        // A layer can't choose its place, only its distance from the edges of its screen.
        if (QScreen *screen = QGuiApplication::screenAt(QPoint(x, y)); screen && !window->handle())
            window->setScreen(screen);
        const QPoint origin = window->screen() ? window->screen()->geometry().topLeft() : QPoint();
        LayerShellQt::Window::get(window)->setMargins(QMargins(x - origin.x(), y - origin.y(), 0, 0));
        window->requestUpdate();
        return;
    }
#endif
    window->setPosition(x, y);
}

bool WallpaperHost::canSeePointer() const { return !isWayland(); }

bool WallpaperHost::hasGlass() const
{
#if defined(Q_OS_MACOS)
    return true;
#else
    return false;
#endif
}

void WallpaperHost::setGlass(QWindow *window, const QRectF &box, double radius, double opacity, bool light)
{
#if defined(Q_OS_MACOS)
    if (window)
        floatingMacGlass(window, box, radius, opacity, light);
#else
    Q_UNUSED(window); Q_UNUSED(box); Q_UNUSED(radius); Q_UNUSED(opacity); Q_UNUSED(light);
#endif
}

QPoint WallpaperHost::pointer() const { return QCursor::pos(); }

void WallpaperHost::letClicksThrough(QWindow *window, bool through)
{
    if (!window || !window->handle())
        return;
#if defined(Q_OS_MACOS)
    floatingMacClickThrough(window, through);
#elif defined(Q_OS_WIN)
    // Changing Qt's flag would hide the window for a moment.
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    const LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) | WS_EX_LAYERED;
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, through ? style | WS_EX_TRANSPARENT : style & ~LONG_PTR(WS_EX_TRANSPARENT));
#else
    window->setFlag(Qt::WindowTransparentForInput, through);
#endif
}
