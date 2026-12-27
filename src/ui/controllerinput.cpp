#include "controllerinput.h"

#include <QCoreApplication>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QMetaMethod>
#include <QMetaProperty>
#include <QVariant>

#include <algorithm>
#include <cmath>

namespace {
constexpr int kRepeatDelayMs = 400;
constexpr int kRepeatIntervalMs = 110;
// The stick counts as pushed past the first and let go under the second.
constexpr float kStickOn = 0.6f;
constexpr float kStickOff = 0.4f;
}

ControllerInput::ControllerInput(QWindow *mainWindow, QObject *parent)
    : QObject(parent)
    , m_mainWindow(mainWindow)
{
    connect(&m_repeat, &QTimer::timeout, this, [this] {
        m_repeat.setInterval(kRepeatIntervalMs);
        send(QEvent::KeyPress, m_direction, true);
    });
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, &ControllerInput::refreshListening);
    connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, &ControllerInput::refreshListening);
    if (mainWindow) {
        const QMetaObject *meta = mainWindow->metaObject();
        const QMetaProperty property = meta->property(meta->indexOfProperty("remoteNavigation"));
        if (property.hasNotifySignal())
            connect(mainWindow, property.notifySignal(), this,
                    staticMetaObject.method(staticMetaObject.indexOfSlot("refreshListening()")));
    }
    m_backend = createControllerBackend(this);
    refreshListening();
}

ControllerInput::~ControllerInput()
{
    delete m_backend;
}

void ControllerInput::refreshListening()
{
    const bool listening = m_mainWindow && m_mainWindow->property("remoteNavigation").toBool()
        && QGuiApplication::applicationState() == Qt::ApplicationActive
        && QGuiApplication::focusWindow();
    if (listening == m_listening)
        return;
    m_listening = listening;
    if (!listening)
        releaseAll();
    emit listeningChanged(listening);
}

int ControllerInput::stickDirection(float x, float y) const
{
    // Stay with the way it is pushed until it is let go, so a diagonal does not flicker.
    if ((m_stick == Qt::Key_Up && y > kStickOff) || (m_stick == Qt::Key_Down && y < -kStickOff)
        || (m_stick == Qt::Key_Right && x > kStickOff) || (m_stick == Qt::Key_Left && x < -kStickOff))
        return m_stick;
    if (std::max(std::fabs(x), std::fabs(y)) < kStickOn)
        return 0;
    if (std::fabs(y) >= std::fabs(x))
        return y > 0 ? Qt::Key_Up : Qt::Key_Down;
    return x > 0 ? Qt::Key_Right : Qt::Key_Left;
}

void ControllerInput::update(const ControllerState &state)
{
    m_stick = stickDirection(state.stickX, state.stickY);
    setDirection(state.up ? Qt::Key_Up
        : state.down ? Qt::Key_Down
        : state.left ? Qt::Key_Left
        : state.right ? Qt::Key_Right : m_stick);
    setButton(Qt::Key_Select, state.a);
    setButton(Qt::Key_Back, state.b);
    setButton(Qt::Key_MediaTogglePlayPause, state.x);
    setButton(Qt::Key_MediaPrevious, state.leftShoulder);
    setButton(Qt::Key_MediaNext, state.rightShoulder);
}

void ControllerInput::send(QEvent::Type type, int key, bool repeat)
{
    if (!m_target)
        return;
    QKeyEvent event(type, key, Qt::NoModifier, QString(), repeat);
    QCoreApplication::sendEvent(m_target, &event);
}

void ControllerInput::setDirection(int key)
{
    if (key == m_direction)
        return;
    const int old = m_direction;
    m_direction = key;
    m_repeat.stop();
    if (old)
        setButton(old, false);
    if (!key)
        return;
    setButton(key, true);
    if (m_held.contains(key))
        m_repeat.start(kRepeatDelayMs);
}

void ControllerInput::setButton(int key, bool down)
{
    if (down == m_held.contains(key))
        return;
    if (down) {
        if (!m_listening)
            return;
        m_target = QGuiApplication::focusWindow();
        m_held.insert(key);
        send(QEvent::KeyPress, key);
    } else {
        m_held.remove(key);
        send(QEvent::KeyRelease, key);
    }
}

void ControllerInput::releaseAll()
{
    m_repeat.stop();
    m_direction = 0;
    m_stick = 0;
    const QSet<int> held = m_held;
    m_held.clear();
    for (int key : held)
        send(QEvent::KeyRelease, key);
}
