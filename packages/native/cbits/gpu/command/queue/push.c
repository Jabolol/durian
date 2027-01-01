#include <assert.h>
#include <stdlib.h>

#include "gpu/command/queue/queue.h"
#include "gpu/draw/state.h"

struct fifo fifo = {
    .lock = PTHREAD_MUTEX_INITIALIZER,
    .space = PTHREAD_COND_INITIALIZER,
};

static struct queue *queue_at(uint32_t index)
{
    struct queue *queue = atomic_load(&fifo.queues[index]);
    if (queue) {
        return queue;
    }

    queue = calloc(1, sizeof(*queue));
    assert(queue && "failed to allocate a gpu channel");
    for (uint32_t i = 0; i < SUBCHANNELS; i++) {
        queue->engines[i] = smaller(i, ENGINE_COUNT);
    }
    threed_reset(&queue->channel);
    atomic_store(&fifo.queues[index], queue);
    return queue;
}

static uint32_t await_space(struct queue *queue, uint32_t limit)
{
    uint32_t tail = atomic_load(&queue->tail);
    while (tail - atomic_load(&queue->head) >= limit) {
        atomic_store(&fifo.full, true);
        if (tail - atomic_load(&queue->head) >= limit) {
            fifo_wake();
            pthread_cond_wait(&fifo.space, &fifo.lock);
        }
    }

    return tail;
}

static void push(struct queue *queue, struct work work)
{
    uint32_t tail = await_space(queue, RING_COUNT);
    queue->ring[tail % RING_COUNT] = work;
    atomic_store_explicit(&queue->tail, tail + 1, memory_order_release);
}

static void push_all(uint32_t channel, enum work_kind kind, uint32_t id,
    const uint64_t *values, uint32_t count)
{
    assert(channel < CHANNEL_COUNT && "unknown gpu channel");
    pthread_mutex_lock(&fifo.lock);
    struct queue *queue = queue_at(channel);
    for (uint32_t i = 0; i < count; i++) {
        push(queue, (struct work) {kind, id, values[i]});
    }
    pthread_mutex_unlock(&fifo.lock);
    fifo_wake();
}

void durian_gpu_submit(
    uint32_t channel, const uint64_t *entries, uint32_t count)
{
    push_all(channel, WORK_ENTRY, 0, entries, count);
}

void durian_gpu_wait(uint32_t channel, uint32_t id, uint32_t value)
{
    push_all(channel, WORK_WAIT, id, &(uint64_t) {value}, 1);
}

void durian_gpu_increment(uint32_t channel, uint32_t id)
{
    push_all(channel, WORK_INCREMENT, id, &(uint64_t) {0}, 1);
}

void durian_gpu_present(const struct durian_surface *surface)
{
    pthread_mutex_lock(&fifo.lock);
    struct queue *queue = queue_at(PRESENT_CHANNEL);
    uint32_t index = await_space(queue, SURFACE_COUNT) % SURFACE_COUNT;
    fifo.surfaces[index] = *surface;
    push(queue, (struct work) {.kind = WORK_PRESENT, .id = index});
    pthread_mutex_unlock(&fifo.lock);
    fifo_wake();
}
