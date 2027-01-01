#include "kernel/call/call.h"
#include "kernel/kernel.h"

uint64_t call_create_event(struct thread *thread)
{
    struct object *event = object_create(OBJECT_EVENT, 0);
    thread->x[1] = handle_add(event);
    thread->x[2] = handle_add(event);
    object_release(event);
    return RESULT_OK;
}

uint64_t call_signal_event(
    __unused struct thread *thread, struct object *event)
{
    object_signal(event);
    return RESULT_OK;
}

uint64_t call_clear_event(__unused struct thread *thread, struct object *event)
{
    event->signalled = false;
    return RESULT_OK;
}

uint64_t call_reset_signal(
    __unused struct thread *thread, struct object *event)
{
    bool signalled = event->signalled;
    event->signalled = false;
    return signalled ? RESULT_OK : RESULT_INVALID_STATE;
}

uint64_t call_close_handle(struct thread *thread)
{
    bool closed = handle_close((uint32_t) thread->x[0]);
    return closed ? RESULT_OK : RESULT_INVALID_HANDLE;
}

uint64_t call_send_request(struct thread *thread, struct object *session)
{
    if (session->kind != OBJECT_SESSION) {
        return RESULT_INVALID_HANDLE;
    }

    request_post(thread, DURIAN_REQUEST_MESSAGE, 0, session->tag);
    return thread->x[0];
}
