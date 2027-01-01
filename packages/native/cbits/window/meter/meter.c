#include "window/meter/meter.h"

#include <dispatch/dispatch.h>
#include <math.h>
#include <unistd.h>

#include "durian/gpu/gpu.h"
#include "durian/host/host.h"

struct counters {
    struct durian_showing showing;
    struct graphics_time graphics_time;
    uint64_t time;
    uint64_t shaders;
    double core;
    double compiler;
    double graphics;
};

static struct counters last;

static struct counters take(void)
{
    return (struct counters) {
        .showing = durian_gpu_take_showing(),
        .graphics_time = graphics_time(),
        .time = durian_host_time(),
        .shaders = durian_gpu_shaders_built(),
        .core = energy_of(getpid()),
        .compiler = energy_compiler(),
        .graphics = energy_graphics(),
    };
}

void meter_start(void)
{
    durian_gpu_restart_showing();
    last = take();
}

static double frame_rate(
    const struct counters *old, const struct counters *now)
{
    uint64_t frames = now->showing.frames - old->showing.frames;
    uint64_t span = frames && old->showing.shown_at
        ? now->showing.shown_at - old->showing.shown_at
        : now->time - old->time;
    return (double) frames * NSEC_PER_SEC / (double) span;
}

static double our_share(struct graphics_time old, struct graphics_time now)
{
    static double share;
    int64_t ours = (int64_t) (now.ours - old.ours);
    int64_t all = (int64_t) (now.all - old.all);
    if (all > 0 && ours >= 0 && ours <= all) {
        share = (double) ours / (double) all;
    }
    return share;
}

struct measurement meter_read(void)
{
    struct counters old = last;
    last = take();
    double seconds = (double) (last.time - old.time) / NSEC_PER_SEC;
    uint64_t longest = last.showing.longest;
    return (struct measurement) {
        .rate = frame_rate(&old, &last),
        .slowest = longest ? NSEC_PER_SEC / (double) longest : 0,
        .shaders = (double) (last.shaders - old.shaders),
        .system = energy_system(),
        .graphics = (last.graphics - old.graphics) / seconds
            * our_share(old.graphics_time, last.graphics_time),
        .core = (last.core - old.core) / seconds,
        .compiler = fmax(last.compiler - old.compiler, 0) / seconds,
    };
}
