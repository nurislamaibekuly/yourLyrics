#include "controllerinput.h"

#include <QDebug>
#include <QHash>
#include <QTimer>

#include <SDL3/SDL.h>

namespace {
constexpr int kPollMs = 20;

class SdlControllerBackend : public QObject
{
public:
    explicit SdlControllerBackend(ControllerInput *input)
        : m_input(input)
    {
        m_poll.setInterval(kPollMs);
        connect(&m_poll, &QTimer::timeout, this, [this] { poll(); });
        connect(input, &ControllerInput::listeningChanged, this, [this](bool listening) {
            if (listening)
                start();
            else
                m_poll.stop();
        });
    }

    ~SdlControllerBackend() override
    {
        for (SDL_Gamepad *pad : std::as_const(m_pads))
            SDL_CloseGamepad(pad);
        if (m_ready)
            SDL_Quit();
    }

private:
    void start()
    {
        // Only layouts that take a remote ever load SDL.
        if (!m_ready) {
            if (m_failed)
                return;
            SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
            // SDL has no window to tell whether the app is in front; ControllerInput does.
            SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
            if (!SDL_Init(SDL_INIT_GAMEPAD)) {
                qWarning() << "[controller] SDL did not start:" << SDL_GetError();
                m_failed = true;
                return;
            }
            m_ready = true;
        }
        m_settling = true;
        m_poll.start();
    }

    void poll()
    {
        SDL_Event event;
        while (SDL_PollEvent(&event)) {
            if (event.type == SDL_EVENT_GAMEPAD_ADDED) {
                const SDL_JoystickID id = event.gdevice.which;
                if (!m_pads.contains(id)) {
                    if (SDL_Gamepad *pad = SDL_OpenGamepad(id))
                        m_pads.insert(id, pad);
                    else
                        qWarning() << "[controller] could not open a controller:" << SDL_GetError();
                }
            } else if (event.type == SDL_EVENT_GAMEPAD_REMOVED) {
                if (SDL_Gamepad *pad = m_pads.take(event.gdevice.which))
                    SDL_CloseGamepad(pad);
            }
        }

        ControllerState state;
        for (SDL_Gamepad *pad : std::as_const(m_pads))
            read(pad, state);
        // A button still held from another app does nothing here until it is let go.
        if (m_settling) {
            if (state.up || state.down || state.left || state.right || state.a || state.b || state.x
                || state.leftShoulder || state.rightShoulder
                || qAbs(state.stickX) > 0.4f || qAbs(state.stickY) > 0.4f)
                return;
            m_settling = false;
        }
        m_input->update(state);
    }

    static void read(SDL_Gamepad *pad, ControllerState &state)
    {
        const auto pressed = [pad](SDL_GamepadButton button) { return SDL_GetGamepadButton(pad, button); };
        state.up |= pressed(SDL_GAMEPAD_BUTTON_DPAD_UP);
        state.down |= pressed(SDL_GAMEPAD_BUTTON_DPAD_DOWN);
        state.left |= pressed(SDL_GAMEPAD_BUTTON_DPAD_LEFT);
        state.right |= pressed(SDL_GAMEPAD_BUTTON_DPAD_RIGHT);
        state.leftShoulder |= pressed(SDL_GAMEPAD_BUTTON_LEFT_SHOULDER);
        state.rightShoulder |= pressed(SDL_GAMEPAD_BUTTON_RIGHT_SHOULDER);
        // Go by what is printed on the button: Nintendo has A and B the other way round.
        for (SDL_GamepadButton button : {SDL_GAMEPAD_BUTTON_SOUTH, SDL_GAMEPAD_BUTTON_EAST,
                                         SDL_GAMEPAD_BUTTON_WEST, SDL_GAMEPAD_BUTTON_NORTH}) {
            if (!pressed(button))
                continue;
            switch (SDL_GetGamepadButtonLabel(pad, button)) {
            case SDL_GAMEPAD_BUTTON_LABEL_A:
            case SDL_GAMEPAD_BUTTON_LABEL_CROSS: state.a = true; break;
            case SDL_GAMEPAD_BUTTON_LABEL_B:
            case SDL_GAMEPAD_BUTTON_LABEL_CIRCLE: state.b = true; break;
            case SDL_GAMEPAD_BUTTON_LABEL_X:
            case SDL_GAMEPAD_BUTTON_LABEL_SQUARE: state.x = true; break;
            default: break;
            }
        }
        // The controller pushed furthest wins. SDL has down as positive.
        const float x = SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTX) / 32767.0f;
        const float y = -SDL_GetGamepadAxis(pad, SDL_GAMEPAD_AXIS_LEFTY) / 32767.0f;
        if (x * x + y * y > state.stickX * state.stickX + state.stickY * state.stickY) {
            state.stickX = x;
            state.stickY = y;
        }
    }

    ControllerInput *m_input;
    QTimer m_poll;
    QHash<SDL_JoystickID, SDL_Gamepad *> m_pads;
    bool m_ready = false;
    bool m_failed = false;
    bool m_settling = false;
};
}

QObject *createControllerBackend(ControllerInput *input)
{
    return new SdlControllerBackend(input);
}
