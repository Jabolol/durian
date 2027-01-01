#include <math.h>

#include "durian/host/host.h"
#include "durian/window/power.h"
#include "window/display/display.h"

#define FRAME_PERIOD 16666667ull
#define REFRESH_LEAD 1000000ull
#define PERIOD_SLACK 200000
#define DRIFT_SHARE  8
#define SHOW_SHARE   4
#define LOAD_BYTES   30000000ull
#define LOAD_SPAN    1000000000ull
#define LOAD_TIME    1000000000ull
#define STORE_LIMIT  200000000ull
#define FAST_SHARE   6
#define SLOW_SHARE   4

static struct {
    _Atomic uint64_t refresh;
    _Atomic uint64_t period;
} panel;

static struct {
    uint64_t start;
    uint64_t bytes;
    _Atomic uint64_t until;
} load;

static uint64_t planned;

void durian_display_follow(uint64_t refresh, uint64_t period)
{
    bool even = fabs(remainder(FRAME_PERIOD, (double) period)) < PERIOD_SLACK;
    panel.refresh = refresh;
    panel.period = even ? period : 0;
}

void durian_display_load(uint64_t bytes)
{
    uint64_t now = durian_host_time();
    if (now > load.start + LOAD_SPAN) {
        load.start = now;
        load.bytes = 0;
    }

    load.bytes += bytes;
    if (load.bytes >= LOAD_BYTES) {
        load.until = now + LOAD_TIME;
    }
}

static int64_t drift(uint64_t time, uint64_t period)
{
    int64_t late = (int64_t) (time - panel.refresh);
    return (int64_t) remainder((double) late, (double) period);
}

static uint64_t earliest(uint64_t now, uint64_t period)
{
    uint64_t refresh = now - REFRESH_LEAD + FRAME_PERIOD;
    return refresh - (uint64_t) drift(refresh, period) - period / SHOW_SHARE;
}

static uint64_t stored(uint64_t now, uint64_t period)
{
    uint64_t first = earliest(now, period);
    return planned > first + period / 2 ? planned - first : 0;
}

uint64_t pace_next(uint64_t last)
{
    uint64_t period = panel.period;
    uint64_t next = last + FRAME_PERIOD;
    if (!period) {
        return next;
    }

    uint64_t store = stored(last, period);
    if (last < load.until) {
        return store < STORE_LIMIT ? next - FRAME_PERIOD / FAST_SHARE : next;
    }
    if (store) {
        return next + FRAME_PERIOD / SLOW_SHARE;
    }

    int64_t late = drift(next - REFRESH_LEAD, period);
    return next - (uint64_t) (late / DRIFT_SHARE);
}

uint64_t pace_show_time(uint64_t now, uint32_t interval)
{
    uint64_t period = panel.period;
    if (!period) {
        return 0;
    }

    uint64_t first = earliest(now, period);
    if (!planned) {
        planned = first + STORE_LIMIT;
    }

    uint64_t next = planned + FRAME_PERIOD * (interval ? interval : 1);
    next -= (uint64_t) drift(next + period / SHOW_SHARE, period);
    planned = next > first ? next : first;
    return planned;
}

uint64_t pace_spare_refresh(uint32_t interval)
{
    uint64_t period = panel.period;
    bool spare = !durian_power_saving() && interval < 2
        && 2 * period < FRAME_PERIOD + PERIOD_SLACK;
    return spare ? period : 0;
}
