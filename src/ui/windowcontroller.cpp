#include "windowcontroller.h"

#include <QEvent>
#include <QScreen>
#include <QTimer>
#include <algorithm>
#include <memory>

#ifdef Q_OS_MACOS
#include <IOKit/pwr_mgt/IOPMLib.h>
void refreshMacWindowShadow(QWindow *window); // wallpaperhost_mac.mm
void keepMacWindowSquare(QWindow *window); // wallpaperhost_mac.mm
#endif

#ifdef Q_OS_WIN
#include <windows.h>
#endif
#ifdef Q_OS_ANDROID
#include <QCoreApplication>
#include <QJniObject>
#endif
#ifdef Q_OS_LINUX
#ifndef Q_OS_ANDROID
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#endif
#endif

namespace {
bool normalWindow(const QWindow *window)
{
    return !(window->windowStates() & (Qt::WindowMaximized | Qt::WindowFullScreen | Qt::WindowMinimized));
}
QRect fitToScreen(QRect rect, const QRect &area)
{
    rect.setSize(rect.size().boundedTo(area.size()));
    rect.moveLeft(std::clamp(rect.x(), area.left(), area.right() - rect.width() + 1));
    rect.moveTop(std::clamp(rect.y(), area.top(), area.bottom() - rect.height() + 1));
    return rect;
}
}

void WindowController::setKeepAwake(bool awake)
{
    if (awake == m_awake)
        return;
    m_awake = awake;
#if defined(Q_OS_MACOS)
    if (awake) {
        IOPMAssertionID id = kIOPMNullAssertionID;
        if (IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionLevelOn,
                                        CFSTR("yourLyrics ambient mode"), &id) == kIOReturnSuccess)
            m_awakeId = id;
    } else if (m_awakeId) {
        IOPMAssertionRelease(m_awakeId);
        m_awakeId = 0;
    }
#elif defined(Q_OS_WIN)
    SetThreadExecutionState(awake ? (ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED) : ES_CONTINUOUS);
#elif defined(Q_OS_ANDROID)
    QNativeInterface::QAndroidApplication::runOnAndroidMainThread([awake]() {
        const QJniObject activity = QNativeInterface::QAndroidApplication::context();
        const QJniObject window = activity.callObjectMethod("getWindow", "()Landroid/view/Window;");
        constexpr jint kKeepScreenOn = 0x00000080;
        if (window.isValid())
            window.callMethod<void>(awake ? "addFlags" : "clearFlags", "(I)V", kKeepScreenOn);
    });
#elif defined(Q_OS_LINUX)
    const auto call = [](const char *method) {
        return QDBusMessage::createMethodCall(QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("/org/freedesktop/ScreenSaver"), QStringLiteral("org.freedesktop.ScreenSaver"),
            QString::fromLatin1(method));
    };
    if (awake) {
        QDBusMessage message = call("Inhibit");
        message << QStringLiteral("yourLyrics") << QStringLiteral("Ambient mode");
        auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(message), this);
        connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, call](QDBusPendingCallWatcher *done) {
            const QDBusPendingReply<uint> reply = *done;
            done->deleteLater();
            if (reply.isError())
                return;
            if (m_awake) {
                m_awakeId = reply.value();
            } else {
                QDBusMessage message = call("UnInhibit");
                message << reply.value();
                QDBusConnection::sessionBus().send(message);
            }
        });
    } else if (m_awakeId) {
        QDBusMessage message = call("UnInhibit");
        message << uint(m_awakeId);
        QDBusConnection::sessionBus().send(message);
        m_awakeId = 0;
    }
#endif
}

void WindowController::applyStyle(QWindow *window, const QString &style)
{
    if (!window || !window->screen()) return;
    auto &state = m_states[window];
    if (!state.initialized) {
        state.initialized = true;
        state.desktop = window->geometry();
        window->installEventFilter(this);
        connect(window, &QObject::destroyed, this, [this, window] { m_states.remove(window); });
    }
    const bool portrait = style == QStringLiteral("ios");
    if (portrait == state.portrait && !state.restoring) return;
    endDrag();
    if (portrait && !state.portrait) {
        if (normalWindow(window)) state.desktop = window->geometry();
        state.desktopState = window->windowStates();
    }
    state.portrait = portrait;
    state.restoring = true;
    const quint64 generation = ++state.generation;
    // The previous style must never leave a native maximum width behind.
    window->setMaximumSize(QSize(16777215, 16777215));
    const QPointer<QWindow> guarded(window);
    if (!normalWindow(window)) {
        auto connection = std::make_shared<QMetaObject::Connection>();
        *connection = connect(window, &QWindow::visibilityChanged, this,
            [this, guarded, style, generation, connection](QWindow::Visibility) {
                if (!guarded || !normalWindow(guarded)) return;
                disconnect(*connection);
                QTimer::singleShot(0, this, [this, guarded, style, generation] {
                    if (guarded) finishStyle(guarded, style, generation);
                });
            });
        window->showNormal();
        // Some platforms update state synchronously without a visibility signal.
        if (normalWindow(window)) {
            disconnect(*connection);
            QTimer::singleShot(0, this, [this, guarded, style, generation] {
                if (guarded) finishStyle(guarded, style, generation);
            });
        }
    } else {
        finishStyle(window, style, generation);
    }
}

void WindowController::finishStyle(QWindow *window, const QString &, quint64 generation)
{
    auto it = m_states.find(window);
    if (it == m_states.end() || !it->restoring || it->generation != generation || !window->screen()) return;
    auto &state = it.value();
    const QRect area = window->screen()->availableGeometry();
    if (state.portrait) {
        const int height = std::min(844, area.height());
        const int width = std::min({390, area.width(), qRound(height * 390.0 / 844.0)});
        QRect portrait(QPoint(), QSize(width, height));
        portrait.moveCenter(state.desktop.center());
        window->setGeometry(fitToScreen(portrait, area));
    } else {
        window->setGeometry(fitToScreen(state.desktop, area));
    }
    state.restoring = false;
    if (!state.portrait) {
        if (state.desktopState.testFlag(Qt::WindowFullScreen)) window->showFullScreen();
        else if (state.desktopState.testFlag(Qt::WindowMaximized)) window->showMaximized();
    }
}

bool WindowController::eventFilter(QObject *object, QEvent *event)
{
    auto *window = qobject_cast<QWindow *>(object);
    auto it = m_states.find(window);
    if (it != m_states.end() && !it->portrait && !it->restoring && normalWindow(window) &&
        (event->type() == QEvent::Move || event->type() == QEvent::Resize))
        it->desktop = window->geometry();
    if (it != m_states.end() && (event->type() == QEvent::Resize || event->type() == QEvent::Show
                                 || event->type() == QEvent::WindowStateChange))
        refreshShadowSoon(window);
    if (object == m_dragWindow && (event->type() == QEvent::Hide || event->type() == QEvent::WindowDeactivate))
        endDrag();
    return QObject::eventFilter(object, event);
}

// macOS cuts the shadow out of what a see-through window shows and then keeps it, so
// after a resize the old outline stays behind. The new frame has to be on screen first:
// follow along during a resize, and once more when it has settled.
void WindowController::refreshShadowSoon(QWindow *window)
{
#ifdef Q_OS_MACOS
    auto &state = m_states[window];
    const QPointer<QWindow> guarded(window);
    if (!state.shadowQueued) {
        state.shadowQueued = true;
        QTimer::singleShot(80, this, [this, guarded] {
            if (!guarded || !m_states.contains(guarded)) return;
            m_states[guarded].shadowQueued = false;
            refreshMacWindowShadow(guarded);
        });
    }
    const quint64 request = ++state.shadowRequest;
    QTimer::singleShot(450, this, [this, guarded, request] {
        if (guarded && m_states.contains(guarded) && m_states[guarded].shadowRequest == request)
            refreshMacWindowShadow(guarded);
    });
#else
    Q_UNUSED(window)
#endif
}

QRect WindowController::resizedGeometry(const QRect &start, Qt::Edges edges, const QPoint &delta,
                                       const QSize &minimum, const QSize &maximum)
{
    QRect result(start);
    const int minW = std::max(1, minimum.width());
    const int minH = std::max(1, minimum.height());
    const int maxW = std::max(minW, maximum.width());
    const int maxH = std::max(minH, maximum.height());
    if (edges.testFlag(Qt::LeftEdge)) {
        const int width = std::clamp(start.width() - delta.x(), minW, maxW);
        result.setLeft(start.right() - width + 1);
    } else if (edges.testFlag(Qt::RightEdge))
        result.setWidth(std::clamp(start.width() + delta.x(), minW, maxW));
    if (edges.testFlag(Qt::TopEdge)) {
        const int height = std::clamp(start.height() - delta.y(), minH, maxH);
        result.setTop(start.bottom() - height + 1);
    } else if (edges.testFlag(Qt::BottomEdge))
        result.setHeight(std::clamp(start.height() + delta.y(), minH, maxH));
    return result;
}

bool WindowController::beginResize(QWindow *window, int edges, const QPointF &globalPosition)
{
    endDrag();
    const auto selected = Qt::Edges(edges);
    if (!window || !normalWindow(window) || !selected) return false;
    if (window->startSystemResize(selected)) return true;
    m_dragWindow = window;
    m_dragEdges = selected;
    m_dragOrigin = globalPosition.toPoint();
    m_dragStart = window->geometry();
    return false;
}

bool WindowController::beginMove(QWindow *window, const QPointF &globalPosition)
{
    endDrag();
    if (!window) return false;
    if (window->startSystemMove()) return true;
    if (!normalWindow(window)) return false;
    m_dragWindow = window;
    m_dragEdges = {};
    m_dragOrigin = globalPosition.toPoint();
    m_dragStart = window->geometry();
    return false;
}

void WindowController::updateDrag(const QPointF &globalPosition)
{
    if (!m_dragWindow) return;
    const QPoint delta = globalPosition.toPoint() - m_dragOrigin;
    if (!m_dragEdges) m_dragWindow->setPosition(m_dragStart.topLeft() + delta);
    else m_dragWindow->setGeometry(resizedGeometry(m_dragStart, m_dragEdges, delta,
        m_dragWindow->minimumSize(), m_dragWindow->maximumSize()));
}

void WindowController::endDrag() { m_dragWindow.clear(); }

void WindowController::keepSquare(QWindow *window)
{
#ifdef Q_OS_MACOS
    if (window) keepMacWindowSquare(window);
#else
    Q_UNUSED(window)
#endif
}
