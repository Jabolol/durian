#pragma once

#import "gpu/metal/metal.h"

#define PICTURE_COUNT 32
#define SHOT_SLOT     PICTURE_COUNT
#define SLOT_COUNT    (PICTURE_COUNT + 1)
#define SCREEN_FORMAT MTLPixelFormatBGRA8Unorm

extern struct projector {
    __strong dispatch_queue_t thread;
    __strong id<MTL4CommandQueue> queue;
    __strong id<MTLResidencySet> residency;
} projector;

struct showing {
    struct durian_surface surface;
    uint32_t picture;
    uint64_t turn;
    uint64_t serial;
};

void pool_create(void);
uint32_t pool_take(id<MTLTexture> source, uint64_t turn);
id<MTLTexture> pool_picture(uint32_t slot);
void pool_finish(uint64_t turn);

void screen_create(CAMetalLayer *layer);
bool screen_is_behind(void);
void screen_catch_up(void);
void screen_show(const struct showing *showing, uint64_t show_at);

void shot_create(void);
void shot_keep(const struct showing *showing);

void painter_create(void);
void painter_paint(
    const struct showing *showing, uint32_t slot, id<MTLTexture> target);

void project(const struct durian_surface *surface, id<MTLTexture> source,
    uint64_t show_at, bool between);
