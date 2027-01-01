#include <assert.h>
#include <string.h>

#include "durian/kernel/memory.h"
#include "kernel/kernel.h"

struct thread *thread_spawn(uint64_t entry, uint64_t argument, uint64_t stack,
    int32_t priority, int32_t core)
{
    uint32_t index = 0;
    struct thread *thread = kernel.threads;
    while (thread->object.references || thread->active) {
        thread++;
        if (++index == THREAD_COUNT) {
            return NULL;
        }
    }

    uint64_t block_address = kernel.blocks_address + index * BLOCK_BYTES;
    *thread = (struct thread) {
        .object = {.kind = OBJECT_THREAD, .references = 1},
        .context = machine_context(index),
        .x = machine_context(index)->x,
        .block = durian_memory_pointer(block_address, BLOCK_BYTES),
        .id = kernel.next_thread_id++,
        .base_priority = priority,
        .priority = priority,
        .core = core,
        .ideal_core = core,
        .affinity = 1ull << core,
        .timer = -1,
    };
    assert(thread->block && "the thread blocks are not mapped");
    memset(thread->block, 0, BLOCK_BYTES);

    *thread->context = (struct context) {
        .x = {argument},
        .sp = stack,
        .pc = entry,
        .block = block_address,
    };
    return thread;
}

void thread_ready(struct thread *thread)
{
    thread->state = THREAD_READY;
    ready_insert(thread);
}

void thread_block(
    struct thread *thread, enum thread_state state, uint64_t timeout)
{
    ready_remove(thread);
    thread->state = state;
    timer_start(thread, timeout);
}

void thread_wake(struct thread *thread, uint64_t result)
{
    for (uint32_t i = 0; i < WAIT_LIMIT && thread->nodes[i].list; i++) {
        list_remove(&thread->nodes[i]);
    }
    timer_remove(thread);
    thread->x[0] = result;
    thread_ready(thread);
}

void thread_yield(struct thread *thread)
{
    ready_remove(thread);
    ready_insert(thread);
}

static int32_t inherited_priority(const struct thread *thread)
{
    int32_t priority = thread->base_priority;
    const struct node *waiter;
    TAILQ_FOREACH (waiter, &thread->lock_waiters, link) {
        if (waiter->thread->priority < priority) {
            priority = waiter->thread->priority;
        }
    }
    return priority;
}

void thread_refresh_priority(struct thread *thread)
{
    for (; thread; thread = thread->lock_owner) {
        int32_t priority = inherited_priority(thread);
        if (priority == thread->priority) {
            return;
        }

        ready_remove(thread);
        thread->priority = priority;
        ready_insert(thread);
    }
}
