// Runs the SDL controller input against SDL's virtual controllers.
#include "controllerinput.h"

#include <QKeyEvent>
#include <QKeySequence>
#include <QtTest>

#include <SDL3/SDL.h>

class RemoteWindow : public QWindow
{
    Q_OBJECT
    Q_PROPERTY(bool remoteNavigation MEMBER remote NOTIFY remoteChanged)
public:
    bool remote = false;
    QStringList keys;
signals:
    void remoteChanged();
protected:
    void keyPressEvent(QKeyEvent *e) override { keys << (e->isAutoRepeat() ? "~" : "+") + name(e); }
    void keyReleaseEvent(QKeyEvent *e) override { keys << "-" + name(e); }
    static QString name(QKeyEvent *e) { return QKeySequence(e->key()).toString(); }
};

class ControllerCheck : public QObject
{
    Q_OBJECT
    RemoteWindow window;
    ControllerInput *input = nullptr;
    SDL_JoystickID id = 0;
    SDL_Joystick *pad = nullptr;

    void plug(SDL_GamepadType type)
    {
        SDL_VirtualJoystickDesc desc;
        SDL_INIT_INTERFACE(&desc);
        desc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
        desc.naxes = SDL_GAMEPAD_AXIS_COUNT;
        desc.nbuttons = SDL_GAMEPAD_BUTTON_COUNT;
        desc.vendor_id = type == SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO ? 0x057e
            : type == SDL_GAMEPAD_TYPE_PS5 ? 0x054c : 0x045e;
        desc.product_id = type == SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO ? 0x2009
            : type == SDL_GAMEPAD_TYPE_PS5 ? 0x0ce6 : 0x02ea;
        id = SDL_AttachVirtualJoystick(&desc);
        QVERIFY2(id, SDL_GetError());
        pad = SDL_OpenJoystick(id);
        QVERIFY2(pad, SDL_GetError());
        QTest::qWait(100);
        QCOMPARE(SDL_GetGamepadTypeForID(id), type);
    }
    void unplug()
    {
        SDL_CloseJoystick(pad);
        SDL_DetachVirtualJoystick(id);
        QTest::qWait(100);
    }
    void press(int button, bool down = true)
    {
        SDL_SetJoystickVirtualButton(pad, button, down);
        QTest::qWait(60);
    }
    void stick(float x, float y)
    {
        SDL_SetJoystickVirtualAxis(pad, SDL_GAMEPAD_AXIS_LEFTX, Sint16(x * 32767));
        SDL_SetJoystickVirtualAxis(pad, SDL_GAMEPAD_AXIS_LEFTY, Sint16(y * 32767));
        QTest::qWait(60);
    }
    QStringList tap(int button)
    {
        window.keys.clear();
        press(button);
        press(button, false);
        return window.keys;
    }

private slots:
    void initTestCase()
    {
        window.show();
        window.requestActivate();
        QVERIFY(QTest::qWaitForWindowActive(&window));
        input = new ControllerInput(&window, this);
        QVERIFY(!input->listening());
        QVERIFY(!SDL_WasInit(SDL_INIT_GAMEPAD));
        window.setProperty("remoteNavigation", true);
        QVERIFY(input->listening());
        QVERIFY(SDL_WasInit(SDL_INIT_GAMEPAD));
    }

    void buttons_data()
    {
        QTest::addColumn<int>("type");
        QTest::addColumn<int>("select");
        QTest::addColumn<int>("back");
        QTest::addColumn<int>("play");
        QTest::newRow("Xbox") << int(SDL_GAMEPAD_TYPE_XBOXONE) << int(SDL_GAMEPAD_BUTTON_SOUTH)
                              << int(SDL_GAMEPAD_BUTTON_EAST) << int(SDL_GAMEPAD_BUTTON_WEST);
        QTest::newRow("PlayStation") << int(SDL_GAMEPAD_TYPE_PS5) << int(SDL_GAMEPAD_BUTTON_SOUTH)
                                     << int(SDL_GAMEPAD_BUTTON_EAST) << int(SDL_GAMEPAD_BUTTON_WEST);
        QTest::newRow("Switch Pro") << int(SDL_GAMEPAD_TYPE_NINTENDO_SWITCH_PRO) << int(SDL_GAMEPAD_BUTTON_EAST)
                                    << int(SDL_GAMEPAD_BUTTON_SOUTH) << int(SDL_GAMEPAD_BUTTON_NORTH);
    }
    void buttons()
    {
        QFETCH(int, type);
        QFETCH(int, select);
        QFETCH(int, back);
        QFETCH(int, play);
        plug(SDL_GamepadType(type));
        const auto once = [](Qt::Key key) {
            const QString name = QKeySequence(key).toString();
            return QStringList{"+" + name, "-" + name};
        };
        QCOMPARE(tap(select), once(Qt::Key_Select));
        QCOMPARE(tap(back), once(Qt::Key_Back));
        QCOMPARE(tap(play), once(Qt::Key_MediaTogglePlayPause));
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_LEFT_SHOULDER), once(Qt::Key_MediaPrevious));
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER), once(Qt::Key_MediaNext));
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_DPAD_UP), once(Qt::Key_Up));
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_DPAD_DOWN), once(Qt::Key_Down));
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_DPAD_LEFT), once(Qt::Key_Left));
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_DPAD_RIGHT), once(Qt::Key_Right));
        unplug();
    }

    void stickMovesAndRepeats()
    {
        plug(SDL_GAMEPAD_TYPE_XBOXONE);
        window.keys.clear();
        stick(0.2f, 0.45f);
        QCOMPARE(window.keys, QStringList());
        stick(0.2f, 0.9f);
        QTest::qWait(700);
        stick(0, 0);
        QCOMPARE(window.keys.first(), QStringLiteral("+Down"));
        QVERIFY(window.keys.count(QStringLiteral("~Down")) >= 2);
        QCOMPARE(window.keys.last(), QStringLiteral("-Down"));
        window.keys.clear();
        stick(-0.9f, 0);
        stick(0, 0);
        QCOMPARE(window.keys, QStringList({"+Left", "-Left"}));
        unplug();
    }

    void unpluggingLetsGo()
    {
        plug(SDL_GAMEPAD_TYPE_XBOXONE);
        window.keys.clear();
        press(SDL_GAMEPAD_BUTTON_DPAD_DOWN);
        unplug();
        QCOMPARE(window.keys, QStringList({"+Down", "-Down"}));
    }

    void ignoredOutsideTheLayout()
    {
        plug(SDL_GAMEPAD_TYPE_XBOXONE);
        window.keys.clear();
        press(SDL_GAMEPAD_BUTTON_SOUTH);
        window.setProperty("remoteNavigation", false);
        QCOMPARE(window.keys, QStringList({"+Select", "-Select"}));
        window.keys.clear();
        // Still held on the way back in: nothing until it is let go.
        window.setProperty("remoteNavigation", true);
        QTest::qWait(100);
        QCOMPARE(window.keys, QStringList());
        press(SDL_GAMEPAD_BUTTON_SOUTH, false);
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_SOUTH), QStringList({"+Select", "-Select"}));
        window.setProperty("remoteNavigation", false);
        QCOMPARE(tap(SDL_GAMEPAD_BUTTON_SOUTH), QStringList());
        window.setProperty("remoteNavigation", true);
        unplug();
    }

    void cleanupTestCase()
    {
        delete input;
        QVERIFY(!SDL_WasInit(SDL_INIT_GAMEPAD));
    }
};

QTEST_MAIN(ControllerCheck)
#include "controllercheck.moc"
