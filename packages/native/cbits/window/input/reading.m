#import <GameController/GameController.h>

#include "durian/host/host.h"
#include "window/input/input.h"

#define STICK_WALK 0.5f

enum control {
    STICK_LEFT = 16,
    STICK_UP,
    STICK_RIGHT,
    STICK_DOWN,
    RIGHT_STICK_LEFT,
    RIGHT_STICK_UP,
    RIGHT_STICK_RIGHT,
    RIGHT_STICK_DOWN,
    CONTROL_COUNT,
};

static _Atomic uint16_t bindings[CONTROL_COUNT];

void durian_input_bind(uint32_t control, uint16_t key)
{
    bindings[control] = key;
}

static float held(GCKeyboardInput *keys, uint32_t control)
{
    return [keys buttonForKeyCode:bindings[control]].value;
}

static void read_keyboard(struct reading *reading)
{
    GCKeyboardInput *keys = GCKeyboard.coalescedKeyboard.keyboardInput;
    if (!keys) {
        return;
    }

    for (uint32_t i = 0; i < STICK_LEFT; i++) {
        reading->buttons |= (uint64_t) (held(keys, i) > 0) << i;
    }
    reading->left[0] += held(keys, STICK_RIGHT) - held(keys, STICK_LEFT);
    reading->left[1] += held(keys, STICK_UP) - held(keys, STICK_DOWN);
    reading->right[0] +=
        held(keys, RIGHT_STICK_RIGHT) - held(keys, RIGHT_STICK_LEFT);
    reading->right[1] +=
        held(keys, RIGHT_STICK_UP) - held(keys, RIGHT_STICK_DOWN);
}

static void read_controller(struct reading *reading)
{
    GCExtendedGamepad *pad = GCController.current.extendedGamepad;
    if (!pad) {
        return;
    }

    GCControllerButtonInput *buttons[STICK_LEFT] = {pad.buttonB, pad.buttonA,
        pad.buttonY, pad.buttonX, pad.leftThumbstickButton,
        pad.rightThumbstickButton, pad.leftShoulder, pad.rightShoulder,
        pad.leftTrigger, pad.rightTrigger, pad.buttonMenu, pad.buttonOptions,
        pad.dpad.left, pad.dpad.up, pad.dpad.right, pad.dpad.down};
    for (uint32_t i = 0; i < STICK_LEFT; i++) {
        reading->buttons |= (uint64_t) buttons[i].isPressed << i;
    }
    reading->left[0] += pad.leftThumbstick.xAxis.value;
    reading->left[1] += pad.leftThumbstick.yAxis.value;
    reading->right[0] += pad.rightThumbstick.xAxis.value;
    reading->right[1] += pad.rightThumbstick.yAxis.value;
}

static uint64_t directions(const float stick[2])
{
    return (stick[0] < -STICK_WALK) | (stick[1] > STICK_WALK) << 1
        | (stick[0] > STICK_WALK) << 2 | (stick[1] < -STICK_WALK) << 3;
}

static void to_circle(float stick[2])
{
    float length = sqrtf(stick[0] * stick[0] + stick[1] * stick[1]);
    if (length > 1) {
        stick[0] /= length;
        stick[1] /= length;
    }
}

static struct reading take(void)
{
    struct reading reading = {0};
    read_keyboard(&reading);
    read_controller(&reading);
    to_circle(reading.left);
    to_circle(reading.right);
    reading.buttons |= directions(reading.left) << 16;
    reading.buttons |= directions(reading.right) << 20;
    return reading;
}

static void run(void)
{
    durian_host_thread("durian input");
    uint64_t next = durian_host_time();
    for (;;) {
        @autoreleasepool {
            shared_write(take());
        }
        next += POLL_PERIOD;
        durian_host_sleep(next);
    }
}

void durian_input_create(uint8_t *shared)
{
    shared_create(shared);
    durian_host_spawn(run);
}
