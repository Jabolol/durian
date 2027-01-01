#pragma once

#include <stdint.h>

struct object;
struct thread;

enum result {
    RESULT_OK = 0x0,
    RESULT_OUT_OF_RESOURCE = 0xce01,
    RESULT_INVALID_ADDRESS = 0xd401,
    RESULT_INVALID_PRIORITY = 0xe001,
    RESULT_INVALID_CORE = 0xe201,
    RESULT_INVALID_HANDLE = 0xe401,
    RESULT_INVALID_COMBINATION = 0xe801,
    RESULT_TIMED_OUT = 0xea01,
    RESULT_CANCELLED = 0xec01,
    RESULT_OUT_OF_RANGE = 0xee01,
    RESULT_INVALID_ENUM = 0xf001,
    RESULT_BUSY = 0xf401,
    RESULT_INVALID_STATE = 0xfa01,
};

typedef uint64_t call_plain(struct thread *thread);
typedef uint64_t call_on_thread(struct thread *thread, struct thread *target);
typedef uint64_t call_on_object(struct thread *thread, struct object *object);

call_plain call_create_thread, call_exit_thread, call_sleep_thread,
    call_current_core, call_wait_synchronization, call_arbitrate_lock,
    call_arbitrate_unlock, call_wait_key, call_signal_key, call_wait_address,
    call_signal_address, call_create_event, call_exit_process,
    call_get_process_id, call_close_handle, call_get_tick, call_nothing,
    call_break, call_print;
call_on_thread call_start_thread, call_get_priority, call_set_priority,
    call_get_cores, call_set_cores, call_get_thread_id, call_set_activity,
    call_get_context, call_cancel_synchronization;
call_on_object call_signal_event, call_clear_event, call_reset_signal,
    call_send_request;

void call_dispatch(struct thread *thread, uint32_t number);
