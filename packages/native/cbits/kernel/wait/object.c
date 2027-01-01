#include "kernel/call/call.h"
#include "kernel/kernel.h"

static uint64_t block_on(
    struct thread *thread, struct object **objects, uint32_t count)
{
    if (thread->cancelled) {
        thread->cancelled = false;
        return RESULT_CANCELLED;
    }

    thread_block(thread, THREAD_WAITING, thread->x[3]);
    for (uint32_t i = 0; i < count; i++) {
        list_append(&objects[i]->waiters, thread, i);
    }
    return thread->x[0];
}

uint64_t call_wait_synchronization(struct thread *thread)
{
    uint32_t count = (uint32_t) thread->x[2];
    if (count > WAIT_LIMIT) {
        return RESULT_OUT_OF_RANGE;
    }

    const uint32_t *handles =
        durian_memory_pointer(thread->x[1], count * sizeof(uint32_t));
    if (count && !handles) {
        return RESULT_INVALID_ADDRESS;
    }

    struct object *objects[WAIT_LIMIT];
    for (uint32_t i = 0; i < count; i++) {
        objects[i] = handle_object(thread, handles[i]);
        if (!objects[i]) {
            return RESULT_INVALID_HANDLE;
        }
        if (objects[i]->signalled) {
            thread->x[1] = i;
            return RESULT_OK;
        }
    }
    return thread->x[3] ? block_on(thread, objects, count) : RESULT_TIMED_OUT;
}

uint64_t call_cancel_synchronization(
    __unused struct thread *thread, struct thread *target)
{
    if (target->state == THREAD_WAITING) {
        thread_wake(target, RESULT_CANCELLED);
    } else {
        target->cancelled = true;
    }
    return RESULT_OK;
}
