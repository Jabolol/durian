#include "kernel/call/call.h"
#include "kernel/kernel.h"

#define CORE_DEFAULT (-2)
#define CORE_KEEP    (-3)

uint64_t call_create_thread(struct thread *thread)
{
    int32_t core = (int32_t) thread->x[5];
    if (core == CORE_DEFAULT) {
        core = kernel.default_core;
    }
    if (core < 0 || core >= CORE_COUNT) {
        return RESULT_INVALID_CORE;
    }
    if ((uint32_t) thread->x[4] >= PRIORITY_COUNT) {
        return RESULT_INVALID_PRIORITY;
    }

    struct thread *created = thread_spawn(thread->x[1], thread->x[2],
        thread->x[3], (int32_t) thread->x[4], core);
    if (!created) {
        return RESULT_OUT_OF_RESOURCE;
    }

    thread->x[1] = handle_add(&created->object);
    object_release(&created->object);
    return RESULT_OK;
}

uint64_t call_start_thread(
    __unused struct thread *thread, struct thread *target)
{
    if (target->state != THREAD_CREATED) {
        return RESULT_INVALID_STATE;
    }

    target->object.references++;
    thread_ready(target);
    return RESULT_OK;
}

uint64_t call_exit_thread(struct thread *thread)
{
    ready_remove(thread);
    thread->state = THREAD_DEAD;
    object_signal(&thread->object);
    object_release(&thread->object);
    return thread->x[0];
}

uint64_t call_sleep_thread(struct thread *thread)
{
    int64_t time = (int64_t) thread->x[0];
    if (time > 0) {
        thread_block(thread, THREAD_SLEEPING, (uint64_t) time);
    } else {
        thread_yield(thread);
    }
    return thread->x[0];
}

uint64_t call_get_priority(struct thread *thread, struct thread *target)
{
    thread->x[1] = (uint32_t) target->base_priority;
    return RESULT_OK;
}

uint64_t call_set_priority(struct thread *thread, struct thread *target)
{
    if ((uint32_t) thread->x[1] >= PRIORITY_COUNT) {
        return RESULT_INVALID_PRIORITY;
    }

    target->base_priority = (int32_t) thread->x[1];
    thread_refresh_priority(target);
    return RESULT_OK;
}

uint64_t call_get_cores(struct thread *thread, struct thread *target)
{
    thread->x[1] = (uint32_t) target->ideal_core;
    thread->x[2] = target->affinity;
    return RESULT_OK;
}

uint64_t call_set_cores(struct thread *thread, struct thread *target)
{
    int32_t core = (int32_t) thread->x[1];
    uint64_t affinity = thread->x[2];
    if (core == CORE_DEFAULT) {
        core = kernel.default_core;
        affinity = 1ull << core;
    }
    if (!affinity || affinity >> CORE_COUNT) {
        return RESULT_INVALID_CORE;
    }
    if (core >= 0 && !(affinity >> core & 1)) {
        return RESULT_INVALID_COMBINATION;
    }

    ready_remove(target);
    if (core != CORE_KEEP) {
        target->ideal_core = core;
    }
    target->affinity = affinity;
    if (!(affinity >> target->core & 1)) {
        target->core = target->ideal_core >= 0 ? target->ideal_core
                                               : __builtin_ctzll(affinity);
    }
    ready_insert(target);
    return RESULT_OK;
}

uint64_t call_current_core(struct thread *thread)
{
    return (uint64_t) thread->core;
}

uint64_t call_get_thread_id(struct thread *thread, struct thread *target)
{
    thread->x[1] = target->id;
    return RESULT_OK;
}
