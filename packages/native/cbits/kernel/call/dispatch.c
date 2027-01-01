#include <stdio.h>

#include "kernel/call/call.h"
#include "kernel/kernel.h"

#define CALL_COUNT 0x80

struct call {
    call_plain *plain;
    call_on_thread *on_thread;
    call_on_object *on_object;
    uint32_t handle;
};

static const struct call calls[CALL_COUNT] = {
    [0x07] = {.plain = call_exit_process},
    [0x08] = {.plain = call_create_thread},
    [0x09] = {.on_thread = call_start_thread},
    [0x0a] = {.plain = call_exit_thread},
    [0x0b] = {.plain = call_sleep_thread},
    [0x0c] = {.on_thread = call_get_priority, .handle = 1},
    [0x0d] = {.on_thread = call_set_priority},
    [0x0e] = {.on_thread = call_get_cores, .handle = 2},
    [0x0f] = {.on_thread = call_set_cores},
    [0x10] = {.plain = call_current_core},
    [0x11] = {.on_object = call_signal_event},
    [0x12] = {.on_object = call_clear_event},
    [0x16] = {.plain = call_close_handle},
    [0x17] = {.on_object = call_reset_signal},
    [0x18] = {.plain = call_wait_synchronization},
    [0x19] = {.on_thread = call_cancel_synchronization},
    [0x1a] = {.plain = call_arbitrate_lock},
    [0x1b] = {.plain = call_arbitrate_unlock},
    [0x1c] = {.plain = call_wait_key},
    [0x1d] = {.plain = call_signal_key},
    [0x1e] = {.plain = call_get_tick},
    [0x21] = {.on_object = call_send_request},
    [0x24] = {.plain = call_get_process_id},
    [0x25] = {.on_thread = call_get_thread_id, .handle = 1},
    [0x26] = {.plain = call_break},
    [0x27] = {.plain = call_print},
    [0x32] = {.on_thread = call_set_activity},
    [0x33] = {.on_thread = call_get_context, .handle = 1},
    [0x34] = {.plain = call_wait_address},
    [0x35] = {.plain = call_signal_address},
    [0x36] = {.plain = call_nothing},
    [0x45] = {.plain = call_create_event},
};

static uint64_t run_call(struct thread *thread, uint32_t number)
{
    const struct call *call = &calls[number < CALL_COUNT ? number : 0];
    if (call->plain) {
        return call->plain(thread);
    }
    if (!call->on_thread && !call->on_object) {
        request_post(thread, DURIAN_REQUEST_CALL, number, 0);
        return thread->x[0];
    }

    struct object *object =
        handle_object(thread, (uint32_t) thread->x[call->handle]);
    if (object && call->on_object) {
        return call->on_object(thread, object);
    }
    if (object && object->kind == OBJECT_THREAD) {
        return call->on_thread(thread, (struct thread *) object);
    }
    return RESULT_INVALID_HANDLE;
}

void call_dispatch(struct thread *thread, uint32_t number)
{
    uint64_t *x = thread->x;
    if (kernel.trace) {
        fprintf(stderr, "[%3llu] call %02x %llx %llx %llx %llx\n", thread->id,
            number, x[0], x[1], x[2], x[3]);
    }
    x[0] = run_call(thread, number);
}
