#include "kernel/call/call.h"
#include "kernel/kernel.h"

static void lock_wait(
    struct thread *thread, struct thread *owner, uint64_t address)
{
    thread->wait_address = address;
    thread->lock_owner = owner;
    thread_block(thread, THREAD_BLOCKED, FOREVER);
    list_append(&owner->lock_waiters, thread, 0);
    thread_refresh_priority(owner);
}

static bool pass_waiters(
    struct thread *owner, struct thread *next, uint64_t address)
{
    bool passed = false;
    struct node *node = TAILQ_FIRST(&owner->lock_waiters);
    while (node) {
        struct node *following = TAILQ_NEXT(node, link);
        struct thread *waiter = node->thread;
        if (waiter->wait_address == address) {
            list_remove(node);
            list_append(&next->lock_waiters, waiter, 0);
            waiter->lock_owner = next;
            passed = true;
        }
        node = following;
    }
    return passed;
}

static void lock_release(
    struct thread *owner, uint64_t address, _Atomic uint32_t *word)
{
    struct thread *next = best_waiter(&owner->lock_waiters, address);
    if (!next) {
        atomic_store(word, 0);
        return;
    }

    list_remove(next->nodes);
    next->lock_owner = NULL;
    bool contended = pass_waiters(owner, next, address);
    atomic_store(word, next->wait_tag | (contended ? LOCK_CONTENDED : 0));
    thread_refresh_priority(owner);
    thread_refresh_priority(next);
    thread_wake(next, RESULT_OK);
}

uint64_t call_arbitrate_lock(struct thread *thread)
{
    _Atomic uint32_t *word = guest_word(thread->x[1]);
    if (!word) {
        return RESULT_INVALID_ADDRESS;
    }
    if (atomic_load(word) != ((uint32_t) thread->x[0] | LOCK_CONTENDED)) {
        return RESULT_OK;
    }

    struct thread *owner = handle_thread(thread, (uint32_t) thread->x[0]);
    if (!owner) {
        return RESULT_INVALID_HANDLE;
    }

    thread->wait_tag = (uint32_t) thread->x[2];
    lock_wait(thread, owner, thread->x[1]);
    return thread->x[0];
}

uint64_t call_arbitrate_unlock(struct thread *thread)
{
    _Atomic uint32_t *word = guest_word(thread->x[0]);
    if (!word) {
        return RESULT_INVALID_ADDRESS;
    }

    lock_release(thread, thread->x[0], word);
    return RESULT_OK;
}

uint64_t call_wait_key(struct thread *thread)
{
    _Atomic uint32_t *lock = guest_word(thread->x[0]);
    _Atomic uint32_t *key = guest_word(thread->x[1]);
    if (!lock || !key) {
        return RESULT_INVALID_ADDRESS;
    }

    thread->wait_lock = thread->x[0];
    thread->wait_address = thread->x[1];
    thread->wait_tag = (uint32_t) thread->x[2];
    atomic_store(key, 1);
    lock_release(thread, thread->x[0], lock);
    if (!thread->x[3]) {
        return RESULT_TIMED_OUT;
    }

    thread_block(thread, THREAD_BLOCKED, thread->x[3]);
    list_append(bucket(kernel.keys, thread->x[1]), thread, 0);
    return thread->x[0];
}

static void hand_over_lock(struct thread *thread)
{
    _Atomic uint32_t *word = guest_word(thread->wait_lock);
    uint32_t value = atomic_load(word);
    while (!atomic_compare_exchange_strong(
        word, &value, value ? value | LOCK_CONTENDED : thread->wait_tag)) {
    }

    struct thread *owner = handle_thread(NULL, value & ~LOCK_CONTENDED);
    if (!owner) {
        thread_wake(thread, value ? RESULT_INVALID_STATE : RESULT_OK);
        return;
    }

    list_remove(thread->nodes);
    timer_remove(thread);
    lock_wait(thread, owner, thread->wait_lock);
}

uint64_t call_signal_key(struct thread *thread)
{
    int32_t count = (int32_t) thread->x[1];
    struct list *waiting = bucket(kernel.keys, thread->x[0]);
    struct thread *next = best_waiter(waiting, thread->x[0]);
    for (int32_t i = 0; next && (count <= 0 || i < count); i++) {
        hand_over_lock(next);
        next = best_waiter(waiting, thread->x[0]);
    }

    _Atomic uint32_t *key = guest_word(thread->x[0]);
    if (!next && key) {
        atomic_store(key, 0);
    }
    return RESULT_OK;
}
