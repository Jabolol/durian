#include <assert.h>
#include <dispatch/dispatch.h>
#include <stdlib.h>

#include "durian/host/host.h"
#include "durian/kernel/memory.h"
#include "durian/window/power.h"
#include "gpu/command/queue/queue.h"
#include "gpu/draw/state.h"
#include "gpu/metal/backend.h"

#define SPIN_COUNT  2000
#define POLL_PERIOD 50000

static struct {
    pthread_mutex_t engines;
    dispatch_semaphore_t ready;
    _Atomic bool sleeping;
    _Atomic bool wanted;
} worker = {.engines = PTHREAD_MUTEX_INITIALIZER};

void fifo_wake(void)
{
    if (atomic_exchange(&worker.sleeping, false)) {
        dispatch_semaphore_signal(worker.ready);
    }
}

void fifo_increment(uint32_t id)
{
    if (id >= DURIAN_SYNCPOINT_COUNT) {
        gpu_report("unknown syncpoint %u", id);
        return;
    }

    threed_flush();
    backend_end_frame();
    syncpoint_queue(id);
    backend_after((struct action) {.syncpoint = true, .id = id});
    backend_submit();
}

static bool present(const struct durian_surface *surface)
{
    for (uint32_t i = 0; i < surface->fence_count; i++) {
        struct durian_fence fence = surface->fences[i];
        if (!syncpoint_queued(fence.id, fence.value)) {
            return false;
        }
    }

    threed_flush();
    backend_present(surface);
    backend_ahead();
    return true;
}

static bool run_work(struct queue *queue, struct work work)
{
    switch (work.kind) {
        case WORK_ENTRY: return entry_run(queue, work.value);
        case WORK_WAIT:
            return syncpoint_queued(work.id, (uint32_t) work.value);
        case WORK_INCREMENT:
            macro_flush(&queue->channel);
            fifo_increment(work.id);
            return true;
        case WORK_PRESENT: return present(&fifo.surfaces[work.id]);
    }
}

static bool run_queue(struct queue *queue)
{
    uint32_t head = atomic_load(&queue->head);
    uint32_t tail = atomic_load_explicit(&queue->tail, memory_order_acquire);
    if (head == tail) {
        return false;
    }

    if (queue != atomic_load(&fifo.queues[PRESENT_CHANNEL])
        && threed.channel != &queue->channel) {
        threed_activate(&queue->channel);
    }
    if (!queue->blocked) {
        backend_begin();
    }

    for (uint32_t at = head; at != tail; at++) {
        queue->blocked = !run_work(queue, queue->ring[at % RING_COUNT]);
        if (queue->blocked) {
            return at != head;
        }

        atomic_store(&queue->head, at + 1);
        if (atomic_load(&fifo.full)) {
            pthread_mutex_lock(&fifo.lock);
            atomic_store(&fifo.full, false);
            pthread_cond_broadcast(&fifo.space);
            pthread_mutex_unlock(&fifo.lock);
        }
    }

    return true;
}

static bool run_queues(bool *blocked)
{
    bool progressed = false;
    *blocked = false;
    pthread_mutex_lock(&worker.engines);
    for (uint32_t i = 0; i <= PRESENT_CHANNEL; i++) {
        struct queue *queue = atomic_load(&fifo.queues[i]);
        if (queue) {
            progressed |= run_queue(queue);
            *blocked |= queue->blocked;
        }
    }
    pthread_mutex_unlock(&worker.engines);
    return progressed;
}

static void finish_pending(void)
{
    pthread_mutex_lock(&worker.engines);
    if (threed.channel) {
        macro_flush(threed.channel);
    }
    threed_flush();
    backend_submit();
    pthread_mutex_unlock(&worker.engines);
}

static void rest(void)
{
    bool blocked;
    atomic_store(&worker.sleeping, true);
    if (run_queues(&blocked) || atomic_load(&worker.wanted)) {
        atomic_store(&worker.sleeping, false);
        return;
    }

    dispatch_semaphore_wait(worker.ready,
        blocked ? dispatch_time(DISPATCH_TIME_NOW, POLL_PERIOD)
                : DISPATCH_TIME_FOREVER);
}

static void work(void)
{
    durian_host_thread("durian gpu");

    uint32_t idle = 0;
    while (true) {
        bool blocked;
        if (run_queues(&blocked)) {
            idle = 0;
            continue;
        }
        if (!idle++ || atomic_exchange(&worker.wanted, false)) {
            finish_pending();
        }
        if (idle > durian_power_spin(SPIN_COUNT) || blocked) {
            rest();
        } else {
            __builtin_arm_yield();
        }
    }
}

void fifo_evict(uint64_t offset, uint64_t size)
{
    pthread_mutex_lock(&worker.engines);
    textures_evict(offset, size);
    if (backend_owed(offset, size)) {
        durian_memory_owe(offset, size);
    }
    pthread_mutex_unlock(&worker.engines);
}

void durian_gpu_settle(uint64_t offset, uint64_t size)
{
    uint64_t serial = backend_owed(offset, size);
    if (serial) {
        atomic_store(&worker.wanted, true);
        fifo_wake();
        backend_wait(serial);
    }
}

void fifo_create(void)
{
    worker.ready = dispatch_semaphore_create(0);
    durian_host_spawn(work);
}
