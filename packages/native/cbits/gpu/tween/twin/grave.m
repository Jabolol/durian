#import "gpu/tween/private.h"

#include <assert.h>

#define GRAVE_LIMIT 0x2000
#define GRAVE_TURNS 8

struct grave {
    __strong id<MTLTexture> texture;
    uint32_t turn;
};

static struct {
    struct grave list[GRAVE_LIMIT];
    uint32_t head;
    uint32_t tail;
} graves;

void twin_bury(id<MTLTexture> texture)
{
    if (texture) {
        assert(graves.tail - graves.head < GRAVE_LIMIT && "out of graves");
        graves.list[graves.tail++ % GRAVE_LIMIT] =
            (struct grave) {texture, tween_turn};
    }
}

void graves_empty(void)
{
    for (; graves.head != graves.tail; graves.head++) {
        struct grave *grave = &graves.list[graves.head % GRAVE_LIMIT];
        if (grave->turn + GRAVE_TURNS > tween_turn) {
            return;
        }

        stream_reside(grave->texture, false);
        grave->texture = nil;
    }
}
