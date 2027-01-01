#include <stdio.h>
#include <string.h>

#include "kernel/call/call.h"
#include "kernel/kernel.h"

#define PROCESS_ID     0x51
#define BREAK_CONTINUE 0x80000000u

struct snapshot {
    uint8_t registers[CONTEXT_TLS];
    __uint128_t v[32];
    uint32_t fpcr;
    uint32_t fpsr;
    uint64_t tls;
};

uint64_t call_get_tick(__unused struct thread *thread)
{
    return durian_kernel_ticks();
}

uint64_t call_exit_process(struct thread *thread)
{
    if (kernel.trace) {
        print_backtrace(thread->context);
    }
    request_post(thread, DURIAN_REQUEST_STOP, 0, 0);
    return thread->x[0];
}

uint64_t call_get_process_id(struct thread *thread)
{
    thread->x[1] = PROCESS_ID;
    return RESULT_OK;
}

uint64_t call_nothing(__unused struct thread *thread)
{
    return RESULT_OK;
}

uint64_t call_break(struct thread *thread)
{
    if (thread->x[0] & BREAK_CONTINUE) {
        return RESULT_OK;
    }

    crash(thread, "the program stopped itself");
    return thread->x[0];
}

uint64_t call_print(struct thread *thread)
{
    const char *text = durian_memory_pointer(thread->x[0], thread->x[1]);
    if (!text) {
        return RESULT_INVALID_ADDRESS;
    }

    fwrite(text, 1, thread->x[1], stdout);
    fflush(stdout);
    return RESULT_OK;
}

uint64_t call_set_activity(struct thread *thread, struct thread *target)
{
    bool paused = thread->x[1] != 0;
    if (target == thread) {
        return RESULT_BUSY;
    }
    if (target->paused == paused) {
        return RESULT_INVALID_STATE;
    }

    ready_remove(target);
    target->paused = paused;
    ready_insert(target);
    return RESULT_OK;
}

uint64_t call_get_context(struct thread *thread, struct thread *target)
{
    struct snapshot *snapshot =
        durian_memory_pointer(thread->x[0], sizeof(struct snapshot));
    if (!snapshot) {
        return RESULT_INVALID_ADDRESS;
    }
    if (!target->paused) {
        return RESULT_INVALID_STATE;
    }

    const struct context *context = target->context;
    memcpy(snapshot->registers, context, sizeof(snapshot->registers));
    memcpy(snapshot->v, context->v, sizeof(snapshot->v));
    snapshot->fpcr = (uint32_t) context->fpcr;
    snapshot->fpsr = (uint32_t) context->fpsr;
    snapshot->tls = context->tls;
    return RESULT_OK;
}
