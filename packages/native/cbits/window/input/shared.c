#include <string.h>

#include "window/input/input.h"

#define TOUCH_OFFSET  0x400
#define NPAD_OFFSET   0x9a00
#define NPAD_BYTES    0x5000
#define STICK_RANGE   32767.0f
#define STYLE_FULL    0x1u
#define NO_COLOR      2
#define ATTRIBUTES    0x3u
#define BATTERY_FULL  4
#define HAS_PLUS      0x2000ull
#define HAS_MINUS     0x4000ull
#define ABXY_ORIENTED 0x800ull

enum {
    LIFO_COUNT = 17,
    STYLES = 7,
    MOTIONS = 6,
    PADS = 10,
};

struct lifo {
    uint64_t reserved;
    uint64_t capacity;
    _Atomic uint64_t tail;
    uint64_t count;
};

struct touch_entry {
    uint64_t index;
    uint64_t sample;
    uint64_t count;
    uint8_t touches[0x280];
};

struct pad_entry {
    uint64_t index;
    uint64_t sample;
    uint64_t buttons;
    int32_t left[2];
    int32_t right[2];
    uint32_t attributes;
    uint32_t reserved;
};

struct motion_entry {
    uint64_t index;
    uint64_t delta;
    uint64_t sample;
    float acceleration[3];
    float velocity[3];
    float angle[3];
    float direction[9];
    uint32_t attributes;
    uint32_t reserved;
};

struct pad {
    uint32_t style;
    uint32_t assignment;
    uint32_t full_color[3];
    uint32_t joy_color[5];
    struct {
        struct lifo header;
        struct pad_entry entries[LIFO_COUNT];
    } styles[STYLES];
    struct {
        struct lifo header;
        struct motion_entry entries[LIFO_COUNT];
    } motions[MOTIONS];
    uint32_t device;
    uint32_t padding;
    uint64_t properties;
    uint32_t system_buttons;
    uint32_t battery[3];
};

_Static_assert(__builtin_offsetof(struct pad, device) == 0x4188, "pad layout");

static struct pad *pad;
static struct lifo *touch;
static uint64_t sample;

void shared_create(uint8_t *shared)
{
    static const uint32_t offsets[] = {0, TOUCH_OFFSET, 0x3400, 0x3800};
    for (uint32_t i = 0; i < sizeof(offsets) / sizeof(offsets[0]); i++) {
        ((struct lifo *) (shared + offsets[i]))->capacity = LIFO_COUNT;
    }
    touch = (struct lifo *) (shared + TOUCH_OFFSET);

    for (uint32_t i = PADS; i--;) {
        pad = (struct pad *) (shared + NPAD_OFFSET + i * NPAD_BYTES);
        pad->full_color[0] = NO_COLOR;
        pad->joy_color[0] = NO_COLOR;
        for (uint32_t j = 0; j < STYLES; j++) {
            pad->styles[j].header.capacity = LIFO_COUNT;
        }
        for (uint32_t j = 0; j < MOTIONS; j++) {
            pad->motions[j].header.capacity = LIFO_COUNT;
        }
    }
    pad->style = STYLE_FULL;
    pad->full_color[0] = 0;
    pad->full_color[1] = 0xff2d2d2d;
    pad->full_color[2] = 0xffe6e6e6;
    pad->device = 1;
    pad->properties = HAS_PLUS | HAS_MINUS | ABXY_ORIENTED;
    pad->battery[0] = BATTERY_FULL;
}

static void push(struct lifo *lifo, const void *entry, size_t size)
{
    uint64_t index = (lifo->tail + 1) % LIFO_COUNT;
    memcpy((uint8_t *) (lifo + 1) + index * size, entry, size);
    lifo->tail = index;
    if (lifo->count < LIFO_COUNT) {
        lifo->count++;
    }
}

void shared_write(struct reading reading)
{
    sample++;
    struct pad_entry buttons = {
        .index = sample,
        .sample = sample,
        .buttons = reading.buttons,
        .left = {(int32_t) (reading.left[0] * STICK_RANGE),
            (int32_t) (reading.left[1] * STICK_RANGE)},
        .right = {(int32_t) (reading.right[0] * STICK_RANGE),
            (int32_t) (reading.right[1] * STICK_RANGE)},
        .attributes = ATTRIBUTES,
    };
    struct motion_entry motion = {
        .index = sample,
        .delta = POLL_PERIOD,
        .sample = sample,
        .acceleration = {0, 0, -1},
        .direction = {1, 0, 0, 0, 1, 0, 0, 0, 1},
        .attributes = 1,
    };
    struct touch_entry touches = {.index = sample, .sample = sample};
    push(&pad->styles[0].header, &buttons, sizeof(buttons));
    push(&pad->styles[6].header, &buttons, sizeof(buttons));
    push(&pad->motions[0].header, &motion, sizeof(motion));
    push(touch, &touches, sizeof(touches));
}
