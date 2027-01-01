#include <assert.h>

#include "kernel/call/call.h"
#include "kernel/kernel.h"

#define OBJECT_COUNT   8192
#define HANDLE_COUNT   4096
#define HANDLE_BITS    15
#define HANDLE_THREAD  0xffff8000u
#define HANDLE_PROCESS 0xffff8001u
#define GENERATIONS    0xffff

struct handle {
    struct object *object;
    uint32_t generation;
    uint32_t next_free;
};

static struct {
    struct handle all[HANDLE_COUNT];
    uint32_t last;
    uint32_t free;
} handles;

static struct {
    struct object all[OBJECT_COUNT];
    uint32_t count;
    struct object *free;
} objects;

struct object *object_create(enum object_kind kind, uint64_t tag)
{
    struct object *object = objects.free;
    if (object) {
        objects.free = object->next_free;
    } else {
        assert(objects.count < OBJECT_COUNT && "out of kernel objects");
        object = &objects.all[objects.count++];
    }

    *object = (struct object) {.kind = kind, .references = 1, .tag = tag};
    return object;
}

void object_signal(struct object *object)
{
    object->signalled = true;
    struct node *node;
    while ((node = TAILQ_FIRST(&object->waiters))) {
        struct thread *thread = node->thread;
        thread_wake(thread, RESULT_OK);
        thread->x[1] = (uint64_t) (node - thread->nodes);
    }
}

void object_release(struct object *object)
{
    assert(object->references && "released an object too often");
    if (--object->references || object->kind == OBJECT_THREAD) {
        return;
    }

    if (object->kind == OBJECT_SESSION) {
        request_post(NULL, DURIAN_REQUEST_CLOSED, 0, object->tag);
    }
    object->next_free = objects.free;
    objects.free = object;
}

static uint32_t handle_value(const struct handle *handle)
{
    uint32_t index = (uint32_t) (handle - handles.all);
    return (handle->generation + 1) << HANDLE_BITS | index;
}

uint32_t handle_add(struct object *object)
{
    uint32_t index = handles.free ? handles.free : ++handles.last;
    assert(index < HANDLE_COUNT && "out of handles");
    struct handle *handle = &handles.all[index];
    handles.free = handle->next_free;
    handle->object = object;
    object->references++;

    return handle_value(handle);
}

static struct handle *find_handle(uint32_t value)
{
    struct handle *handle = &handles.all[value % HANDLE_COUNT];
    return handle->object && handle_value(handle) == value ? handle : NULL;
}

struct object *handle_object(struct thread *current, uint32_t value)
{
    if (value == HANDLE_THREAD && current) {
        return &current->object;
    }
    if (value == HANDLE_PROCESS) {
        return &kernel.process;
    }

    struct handle *handle = find_handle(value);
    return handle ? handle->object : NULL;
}

struct thread *handle_thread(struct thread *current, uint32_t value)
{
    struct object *object = handle_object(current, value);
    return object && object->kind == OBJECT_THREAD ? (struct thread *) object
                                                   : NULL;
}

bool handle_close(uint32_t value)
{
    struct handle *handle = find_handle(value);
    if (!handle) {
        return false;
    }

    struct object *object = handle->object;
    handle->object = NULL;
    handle->generation = (handle->generation + 1) % GENERATIONS;
    handle->next_free = handles.free;
    handles.free = value % HANDLE_COUNT;
    object_release(object);
    return true;
}

struct object *durian_object_create(uint32_t kind, uint64_t tag)
{
    kernel_lock();
    struct object *object = object_create(kind, tag);
    kernel_unlock();
    return object;
}

void durian_object_release(struct object *object)
{
    kernel_lock();
    object_release(object);
    kernel_unlock();
}

void durian_event_signal(struct object *event)
{
    kernel_lock();
    object_signal(event);
    schedule();
    kernel_unlock();
}

void durian_event_clear(struct object *event)
{
    kernel_lock();
    event->signalled = false;
    kernel_unlock();
}

uint32_t durian_handle_add(struct object *object)
{
    kernel_lock();
    uint32_t handle = handle_add(object);
    kernel_unlock();
    return handle;
}

uint64_t durian_handle_tag(uint32_t handle)
{
    kernel_lock();
    const struct object *object = handle_object(NULL, handle);
    uint64_t tag = object ? object->tag : UINT64_MAX;
    kernel_unlock();
    return tag;
}
