#include "window/display/display.h"

#include <assert.h>

#include "durian/host/host.h"
#include "durian/kernel/kernel.h"

#define LATE_ROOM 13000000

enum {
    SLOT_COUNT = 64,
    QUEUE_COUNT = 64,
    NO_SLOT = -1,
};

enum slot_state {
    SLOT_BUSY,
    SLOT_FREE,
    SLOT_QUEUED,
};

struct slot {
    enum slot_state state;
    uint64_t freed_at;
    struct durian_surface surface;
};

static struct {
    pthread_mutex_t lock;
    pthread_cond_t changed;
    struct slot slots[SLOT_COUNT];
    uint32_t queue[QUEUE_COUNT];
    uint32_t head;
    uint32_t tail;
    int32_t shown;
    uint32_t frames_left;
    uint64_t releases;
    struct object *vsync;
    struct object *freed;
} display = {
    .lock = PTHREAD_MUTEX_INITIALIZER,
    .changed = PTHREAD_COND_INITIALIZER,
    .shown = NO_SLOT,
};

static void release(uint32_t slot)
{
    display.slots[slot].state = SLOT_FREE;
    display.slots[slot].freed_at = ++display.releases;
    pthread_cond_broadcast(&display.changed);
    durian_event_signal(display.freed);
}

static bool show_next(uint64_t now)
{
    if (display.head == display.tail) {
        return false;
    }

    uint32_t slot = display.queue[display.head++ % QUEUE_COUNT];
    struct slot *next = &display.slots[slot];
    if (next->state != SLOT_QUEUED) {
        return true;
    }

    struct durian_surface *surface = &next->surface;
    surface->refresh = pace_spare_refresh(surface->swap_interval);
    surface->show_at =
        pace_show_time(now, surface->swap_interval) + surface->refresh;
    durian_gpu_present(surface);
    if (display.shown != NO_SLOT && display.shown != (int32_t) slot) {
        release((uint32_t) display.shown);
    }
    next->state = SLOT_BUSY;
    display.shown = (int32_t) slot;
    display.frames_left = surface->swap_interval;
    return true;
}

static void wait_for_late_frame(uint64_t now)
{
    uint64_t end = now + LATE_ROOM;
    uint64_t time = durian_host_time();
    while (display.head == display.tail && time < end) {
        struct timespec rest = {.tv_nsec = (long) (end - time)};
        pthread_cond_timedwait_relative_np(
            &display.changed, &display.lock, &rest);
        time = durian_host_time();
    }
}

static void tick(uint64_t now)
{
    pthread_mutex_lock(&display.lock);
    if (display.frames_left) {
        display.frames_left--;
    }
    bool late = !display.frames_left && !show_next(now);
    durian_event_signal(display.vsync);
    if (late) {
        wait_for_late_frame(now);
        show_next(now);
    }
    pthread_mutex_unlock(&display.lock);
}

static void run(void)
{
    durian_host_thread("durian display");
    uint64_t next = durian_host_time();
    for (;;) {
        next = pace_next(next);
        durian_host_sleep(next);
        tick(next);
    }
}

void durian_display_create(struct object *vsync, struct object *freed)
{
    display.vsync = vsync;
    display.freed = freed;
    durian_host_spawn(run);
}

void durian_display_set_buffer(uint32_t slot, bool present)
{
    assert(slot < SLOT_COUNT && "a buffer slot is out of range");
    pthread_mutex_lock(&display.lock);
    if (present) {
        release(slot);
    } else {
        display.slots[slot].state = SLOT_BUSY;
    }
    pthread_mutex_unlock(&display.lock);
}

static int32_t oldest_free(void)
{
    int32_t best = NO_SLOT;
    uint64_t oldest = UINT64_MAX;
    for (int32_t i = 0; i < SLOT_COUNT; i++) {
        const struct slot *slot = &display.slots[i];
        if (slot->state == SLOT_FREE && slot->freed_at < oldest) {
            oldest = slot->freed_at;
            best = i;
        }
    }
    return best;
}

int32_t durian_display_dequeue(bool wait)
{
    pthread_mutex_lock(&display.lock);
    int32_t slot = oldest_free();
    while (wait && slot == NO_SLOT) {
        durian_event_clear(display.freed);
        pthread_cond_wait(&display.changed, &display.lock);
        slot = oldest_free();
    }
    if (slot != NO_SLOT) {
        display.slots[slot].state = SLOT_BUSY;
    }
    if (oldest_free() == NO_SLOT) {
        durian_event_clear(display.freed);
    }
    pthread_mutex_unlock(&display.lock);
    return slot;
}

uint32_t durian_display_queue(
    uint32_t slot, const struct durian_surface *surface)
{
    assert(slot < SLOT_COUNT && "a buffer slot is out of range");
    pthread_mutex_lock(&display.lock);
    display.slots[slot].surface = *surface;
    display.slots[slot].state = SLOT_QUEUED;
    display.queue[display.tail++ % QUEUE_COUNT] = slot;
    uint32_t pending = display.tail - display.head;
    pthread_cond_broadcast(&display.changed);
    pthread_mutex_unlock(&display.lock);
    return pending;
}

void durian_display_reset(void)
{
    pthread_mutex_lock(&display.lock);
    for (uint32_t i = 0; i < SLOT_COUNT; i++) {
        display.slots[i].state = SLOT_BUSY;
    }
    display.head = display.tail;
    display.shown = NO_SLOT;
    pthread_mutex_unlock(&display.lock);
}
