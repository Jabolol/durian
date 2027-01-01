#include "kernel/kernel.h"

void list_append(struct list *list, struct thread *thread, uint32_t index)
{
    struct node *node = &thread->nodes[index];
    node->thread = thread;
    node->list = list;
    if (TAILQ_EMPTY(list)) {
        TAILQ_INIT(list);
    }
    TAILQ_INSERT_TAIL(list, node, link);
}

void list_remove(struct node *node)
{
    TAILQ_REMOVE(node->list, node, link);
    node->list = NULL;
}

static bool queued(const struct thread *thread)
{
    return thread->state == THREAD_READY && !thread->paused;
}

void ready_insert(struct thread *thread)
{
    if (queued(thread)) {
        struct core *core = &kernel.cores[thread->core];
        list_append(&core->ready[thread->priority], thread, 0);
        core->ready_mask |= 1ull << thread->priority;
    }
}

void ready_remove(struct thread *thread)
{
    if (queued(thread)) {
        struct core *core = &kernel.cores[thread->core];
        list_remove(thread->nodes);
        if (TAILQ_EMPTY(&core->ready[thread->priority])) {
            core->ready_mask &= ~(1ull << thread->priority);
        }
    }
}

static struct thread *ready_first(const struct core *core)
{
    uint64_t mask = core->ready_mask;
    return mask ? TAILQ_FIRST(&core->ready[__builtin_ctzll(mask)])->thread
                : NULL;
}

static struct thread *movable(
    const struct core *core, int32_t thief, int32_t limit)
{
    const struct thread *top = ready_first(core);
    for (uint64_t mask = core->ready_mask; mask; mask &= mask - 1) {
        int32_t priority = __builtin_ctzll(mask);
        if (priority >= limit) {
            break;
        }

        const struct node *node;
        TAILQ_FOREACH (node, &core->ready[priority], link) {
            struct thread *thread = node->thread;
            if (thread != top && thread->affinity >> thief & 1) {
                return thread;
            }
        }
    }

    return NULL;
}

static struct thread *stealable(int32_t thief)
{
    struct thread *best = NULL;
    for (int32_t i = 0; i < CORE_COUNT; i++) {
        int32_t limit = best ? best->priority : PRIORITY_COUNT;
        struct thread *thread = movable(&kernel.cores[i], thief, limit);
        best = thread ? thread : best;
    }

    return best;
}

void schedule(void)
{
    for (int32_t i = 0; i < CORE_COUNT; i++) {
        struct thread *thread =
            kernel.cores[i].ready_mask ? NULL : stealable(i);
        if (thread) {
            ready_remove(thread);
            thread->core = i;
            ready_insert(thread);
        }
    }

    bool paused = durian_kernel_paused();
    for (int32_t i = 0; i < CORE_COUNT; i++) {
        struct core *core = &kernel.cores[i];
        struct thread *thread = paused ? NULL : ready_first(core);
        if (core->selected != thread) {
            core->selected = thread;
            core_kick(core);
        }
    }
}
