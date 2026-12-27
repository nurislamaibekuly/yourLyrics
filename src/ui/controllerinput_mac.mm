#include "controllerinput.h"

#import <GameController/GameController.h>

@interface YLControllerObserver : NSObject
- (instancetype)initWithInput:(ControllerInput *)input;
- (void)stop;
@end

@implementation YLControllerObserver {
    ControllerInput *_input;
}

- (instancetype)initWithInput:(ControllerInput *)input
{
    if ((self = [super init])) {
        _input = input;
        if (@available(macOS 11.3, *))
            GCController.shouldMonitorBackgroundEvents = NO;
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserver:self selector:@selector(connected:)
                       name:GCControllerDidConnectNotification object:nil];
        [center addObserver:self selector:@selector(disconnected:)
                       name:GCControllerDidDisconnectNotification object:nil];
        for (GCController *controller in GCController.controllers)
            [self attach:controller];
    }
    return self;
}

- (void)stop
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    for (GCController *controller in GCController.controllers)
        controller.extendedGamepad.valueChangedHandler = nil;
    _input = nullptr;
}

- (void)connected:(NSNotification *)note
{
    [self attach:note.object];
}

- (void)disconnected:(NSNotification *)note
{
    GCController *controller = note.object;
    controller.extendedGamepad.valueChangedHandler = nil;
    if (_input)
        _input->releaseAll();
}

- (void)attach:(GCController *)controller
{
    __weak YLControllerObserver *weakSelf = self;
    controller.extendedGamepad.valueChangedHandler = ^(GCExtendedGamepad *pad, GCControllerElement *) {
        [weakSelf read:pad];
    };
}

- (void)read:(GCExtendedGamepad *)pad
{
    if (!_input)
        return;
    ControllerState state;
    state.up = pad.dpad.up.pressed;
    state.down = pad.dpad.down.pressed;
    state.left = pad.dpad.left.pressed;
    state.right = pad.dpad.right.pressed;
    state.a = pad.buttonA.pressed;
    state.b = pad.buttonB.pressed;
    state.x = pad.buttonX.pressed;
    state.leftShoulder = pad.leftShoulder.pressed;
    state.rightShoulder = pad.rightShoulder.pressed;
    state.stickX = pad.leftThumbstick.xAxis.value;
    state.stickY = pad.leftThumbstick.yAxis.value;
    _input->update(state);
}

@end

namespace {
class GameControllerBackend : public QObject
{
public:
    explicit GameControllerBackend(ControllerInput *input)
        : m_observer([[YLControllerObserver alloc] initWithInput:input])
    {
    }
    ~GameControllerBackend() override { [m_observer stop]; }

private:
    YLControllerObserver *m_observer;
};
}

QObject *createControllerBackend(ControllerInput *input)
{
    return new GameControllerBackend(input);
}
