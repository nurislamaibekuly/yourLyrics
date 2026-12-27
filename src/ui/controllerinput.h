#pragma once

#include <QEvent>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <QWindow>

// What a controller has pressed right now. The stick goes from -1 to 1, up and right positive.
struct ControllerState
{
    bool up = false, down = false, left = false, right = false;
    bool a = false, b = false, x = false;
    bool leftShoulder = false, rightShoulder = false;
    float stickX = 0, stickY = 0;
};

// Game controllers as a remote for the tvOS layout. Buttons become the key presses
// a TV remote sends, so everything the remote reaches works the same way.
// Reading the controller is up to the backend: Apple's framework on the Mac, SDL elsewhere.
class ControllerInput : public QObject
{
    Q_OBJECT

public:
    // `mainWindow` has the QML property `remoteNavigation`: whether the layout takes a remote.
    explicit ControllerInput(QWindow *mainWindow, QObject *parent = nullptr);
    ~ControllerInput() override;

    // In front, and in a layout that takes a remote.
    bool listening() const { return m_listening; }
    void update(const ControllerState &state);
    void releaseAll();

signals:
    void listeningChanged(bool listening);

private slots:
    void refreshListening();

private:
    int stickDirection(float x, float y) const;
    void setDirection(int key);
    void setButton(int key, bool down);
    void send(QEvent::Type type, int key, bool repeat = false);

    QPointer<QWindow> m_mainWindow;
    // Where the held keys went, so their releases follow.
    QPointer<QWindow> m_target;
    QSet<int> m_held;
    int m_direction = 0;
    int m_stick = 0;
    bool m_listening = false;
    QTimer m_repeat;
    QObject *m_backend = nullptr;
};

// Reads the controllers and calls update() on `input`. Deleted before `input`.
QObject *createControllerBackend(ControllerInput *input);
