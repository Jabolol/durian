#include <stdatomic.h>

#include "durian/host/host.h"
#import "gpu/present/present.h"

#define SHOW_LEAD 20000000ull
#define PATIENCE  120

static struct {
    __strong CAMetalLayer *layer;
    bool skipped;
    _Atomic uint64_t frames;
    _Atomic uint64_t shown_at;
    _Atomic uint64_t longest;
    _Atomic uint32_t late;
} screen;

void screen_create(CAMetalLayer *layer)
{
    layer.device = metal.device;
    layer.pixelFormat = SCREEN_FORMAT;
    layer.framebufferOnly = NO;
    layer.maximumDrawableCount = 3;
    layer.opaque = YES;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    layer.colorspace = space;
    CGColorSpaceRelease(space);
    [projector.queue addResidencySet:layer.residencySet];
    screen.layer = layer;
}

static void count_frame(uint64_t time)
{
    uint64_t before = atomic_exchange(&screen.shown_at, time);
    uint64_t gap = before ? time - before : 0;
    __c11_atomic_fetch_max(&screen.longest, gap, __ATOMIC_RELAXED);
    atomic_fetch_add(&screen.frames, 1);
}

static void count_late(uint64_t time, uint64_t show_at, uint64_t refresh)
{
    if (refresh && time > show_at + refresh + refresh / 2) {
        atomic_fetch_add(&screen.late, 1);
    } else {
        screen.late = 0;
    }
}

bool screen_is_behind(void)
{
    return screen.late >= PATIENCE;
}

void screen_catch_up(void)
{
    screen.late = 0;
}

void screen_show(const struct showing *showing, uint64_t show_at)
{
    if (show_at) {
        durian_host_sleep(show_at - SHOW_LEAD);
    }

    id<CAMetalDrawable> drawable = [screen.layer nextDrawable];
    bool passed = show_at && durian_host_time() > show_at;
    screen.skipped = passed && !screen.skipped;
    if (!drawable || screen.skipped) {
        return;
    }

    [projector.queue waitForDrawable:drawable];
    painter_paint(showing, showing->picture, drawable.texture);
    [projector.queue signalDrawable:drawable];
    uint64_t refresh = showing->surface.refresh;
    [drawable addPresentedHandler:^(id<MTLDrawable> shown) {
        if (shown.presentedTime > 0) {
            uint64_t time = (uint64_t) (shown.presentedTime * NSEC_PER_SEC);
            count_frame(time);
            count_late(time, show_at, refresh);
        }
    }];
    [drawable presentAtTime:(CFTimeInterval) show_at / NSEC_PER_SEC];
}

bool durian_gpu_has_shown(void)
{
    return screen.frames;
}

void durian_gpu_restart_showing(void)
{
    screen.shown_at = 0;
    screen.longest = 0;
}

struct durian_showing durian_gpu_take_showing(void)
{
    return (struct durian_showing) {
        .frames = screen.frames,
        .shown_at = screen.shown_at,
        .longest = atomic_exchange(&screen.longest, 0),
    };
}
