#include <mach/mach_time.h>

#include "kernel/kernel.h"

#define STOP_ROOM 24000

struct moment {
    uint64_t stopped_at;
    uint64_t lag;
};

static _Atomic struct moment moment;

static uint64_t count(void)
{
    struct moment now = moment;
    return (now.stopped_at ? now.stopped_at : mach_absolute_time()) - now.lag;
}

uint64_t durian_kernel_ticks(void)
{
    return count() * 4 / 5;
}

uint64_t durian_kernel_time(void)
{
    return count() * 125 / 3;
}

uint64_t clock_lag(void)
{
    struct moment now = moment;
    return now.lag;
}

bool durian_kernel_paused(void)
{
    struct moment now = moment;
    return now.stopped_at;
}

void durian_kernel_pause(bool paused)
{
    kernel_lock();
    struct moment now = moment;
    uint64_t time = mach_absolute_time();
    if (paused && !now.stopped_at) {
        now.stopped_at = time + STOP_ROOM;
    } else if (!paused && now.stopped_at) {
        now.lag += time > now.stopped_at ? time - now.stopped_at : 0;
        now.stopped_at = 0;
    }
    moment = now;
    schedule();
    timers_wake();
    kernel_unlock();
}
