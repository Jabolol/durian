#include <assert.h>
#include <os/lock.h>
#include <stdatomic.h>

#include "durian/kernel/kernel.h"
#include "gpu/gpu.h"

#define WAITER_COUNT 1024

struct point {
    _Atomic uint32_t value;
    _Atomic uint32_t queued;
    _Atomic uint32_t limit;
};

struct waiter {
    struct object *event;
    uint32_t id;
    uint32_t threshold;
};

static struct {
    os_unfair_lock lock;
    struct point points[DURIAN_SYNCPOINT_COUNT];
    struct waiter waiters[WAITER_COUNT];
    uint32_t count;
} sync = {.lock = OS_UNFAIR_LOCK_INIT};

static struct point *point_at(uint32_t id)
{
    assert(id < DURIAN_SYNCPOINT_COUNT && "unknown syncpoint");
    return &sync.points[id];
}

static bool reached(uint32_t value, uint32_t threshold)
{
    return (int32_t) (value - threshold) >= 0;
}

static void remove_waiter(uint32_t index)
{
    sync.waiters[index] = sync.waiters[--sync.count];
}

void syncpoint_finish(uint32_t id)
{
    os_unfair_lock_lock(&sync.lock);
    uint32_t value = atomic_fetch_add(&point_at(id)->value, 1) + 1;
    for (uint32_t i = sync.count; i-- > 0;) {
        struct waiter waiter = sync.waiters[i];
        if (waiter.id == id && reached(value, waiter.threshold)) {
            remove_waiter(i);
            durian_event_signal(waiter.event);
        }
    }
    os_unfair_lock_unlock(&sync.lock);
}

void syncpoint_queue(uint32_t id)
{
    atomic_fetch_add(&point_at(id)->queued, 1);
}

bool syncpoint_queued(uint32_t id, uint32_t value)
{
    return id >= DURIAN_SYNCPOINT_COUNT
        || reached(atomic_load(&point_at(id)->queued), value);
}

uint32_t durian_syncpoint_read(uint32_t id)
{
    return atomic_load(&point_at(id)->value);
}

uint32_t durian_syncpoint_reserve(uint32_t id, uint32_t count)
{
    return atomic_fetch_add(&point_at(id)->limit, count) + count;
}

void durian_syncpoint_increment(uint32_t id)
{
    syncpoint_queue(id);
    syncpoint_finish(id);
    fifo_wake();
}

void durian_syncpoint_notify(
    uint32_t id, uint32_t threshold, struct object *event)
{
    os_unfair_lock_lock(&sync.lock);
    if (reached(durian_syncpoint_read(id), threshold)) {
        durian_event_signal(event);
    } else {
        assert(sync.count < WAITER_COUNT && "too many syncpoint waiters");
        sync.waiters[sync.count++] = (struct waiter) {event, id, threshold};
    }
    os_unfair_lock_unlock(&sync.lock);
}

void durian_syncpoint_cancel(struct object *event)
{
    os_unfair_lock_lock(&sync.lock);
    for (uint32_t i = sync.count; i-- > 0;) {
        if (sync.waiters[i].event == event) {
            remove_waiter(i);
        }
    }
    os_unfair_lock_unlock(&sync.lock);
}
