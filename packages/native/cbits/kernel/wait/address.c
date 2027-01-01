#include "kernel/call/call.h"
#include "kernel/kernel.h"

enum address_wait {
    WAIT_IF_LESS,
    DECREMENT_AND_WAIT_IF_LESS,
    WAIT_IF_EQUAL,
};

enum address_signal {
    SIGNAL,
    SIGNAL_AND_INCREMENT_IF_EQUAL,
    SIGNAL_AND_MODIFY_IF_EQUAL,
};

struct list *bucket(struct list *lists, uint64_t address)
{
    return &lists[(address >> 2 ^ address >> 8) % BUCKET_COUNT];
}

struct thread *best_waiter(const struct list *list, uint64_t address)
{
    struct thread *best = NULL;
    const struct node *node;
    TAILQ_FOREACH (node, list, link) {
        struct thread *thread = node->thread;
        if (thread->wait_address == address
            && (!best || thread->priority < best->priority)) {
            best = thread;
        }
    }
    return best;
}

static bool should_wait(
    _Atomic uint32_t *word, uint32_t type, int32_t expected)
{
    uint32_t value = atomic_load(word);
    if (type == WAIT_IF_EQUAL) {
        return (int32_t) value == expected;
    }

    while (type == DECREMENT_AND_WAIT_IF_LESS && (int32_t) value < expected
        && !atomic_compare_exchange_strong(word, &value, value - 1)) {
    }
    return (int32_t) value < expected;
}

uint64_t call_wait_address(struct thread *thread)
{
    _Atomic uint32_t *word = guest_word(thread->x[0]);
    uint32_t type = (uint32_t) thread->x[1];
    if (!word || type > WAIT_IF_EQUAL) {
        return word ? RESULT_INVALID_ENUM : RESULT_INVALID_ADDRESS;
    }
    if (!should_wait(word, type, (int32_t) thread->x[2])) {
        return RESULT_INVALID_STATE;
    }
    if (!thread->x[3]) {
        return RESULT_TIMED_OUT;
    }

    thread->wait_address = thread->x[0];
    thread_block(thread, THREAD_BLOCKED, thread->x[3]);
    list_append(bucket(kernel.addresses, thread->x[0]), thread, 0);
    return thread->x[0];
}

static uint32_t modified_value(uint64_t address, uint32_t value, int32_t count)
{
    int32_t waiting = 0;
    const struct node *node;
    TAILQ_FOREACH (node, bucket(kernel.addresses, address), link) {
        waiting += node->thread->wait_address == address;
    }
    if (!waiting) {
        return value + 1;
    }
    return count <= 0 || waiting <= count ? value - 1 : value;
}

static void wake_waiters(uint64_t address, int32_t count)
{
    const struct list *waiting = bucket(kernel.addresses, address);
    struct thread *next = best_waiter(waiting, address);
    for (int32_t i = 0; next && (count <= 0 || i < count); i++) {
        thread_wake(next, RESULT_OK);
        next = best_waiter(waiting, address);
    }
}

uint64_t call_signal_address(struct thread *thread)
{
    _Atomic uint32_t *word = guest_word(thread->x[0]);
    uint32_t type = (uint32_t) thread->x[1];
    uint32_t expected = (uint32_t) thread->x[2];
    int32_t count = (int32_t) thread->x[3];
    if (!word || type > SIGNAL_AND_MODIFY_IF_EQUAL) {
        return word ? RESULT_INVALID_ENUM : RESULT_INVALID_ADDRESS;
    }

    if (type != SIGNAL) {
        uint32_t value = type == SIGNAL_AND_INCREMENT_IF_EQUAL
            ? expected + 1
            : modified_value(thread->x[0], expected, count);
        if (!atomic_compare_exchange_strong(word, &expected, value)) {
            return RESULT_INVALID_STATE;
        }
    }

    wake_waiters(thread->x[0], count);
    return RESULT_OK;
}
