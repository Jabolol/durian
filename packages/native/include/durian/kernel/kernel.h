#pragma once

#include <stdbool.h>
#include <stdint.h>

struct object;
struct thread;

enum object_kind {
    OBJECT_THREAD,
    OBJECT_EVENT,
    OBJECT_SESSION,
    OBJECT_SHARE,
    OBJECT_PROCESS,
};

enum durian_request_kind {
    DURIAN_REQUEST_CALL,
    DURIAN_REQUEST_MESSAGE,
    DURIAN_REQUEST_CLOSED,
    DURIAN_REQUEST_STOP,
};

struct durian_request {
    uint32_t kind;
    uint32_t number;
    uint64_t tag;
    uint64_t *registers;
    uint8_t *message;
    struct thread *thread;
};

void durian_kernel_create(
    uint64_t blocks_address, uint64_t blocks_offset, bool trace);

uint32_t durian_kernel_prepare(
    uint64_t entry, uint64_t stack, int32_t priority, int32_t core);

void durian_kernel_start(uint32_t handle, uint64_t first, uint64_t second);

void durian_kernel_stop(void);

void durian_kernel_destroy(void);

void durian_request_next(struct durian_request *request);

void durian_request_finish(struct thread *thread);

struct object *durian_object_create(uint32_t kind, uint64_t tag);

void durian_object_release(struct object *object);

void durian_event_signal(struct object *event);

void durian_event_clear(struct object *event);

uint32_t durian_handle_add(struct object *object);

uint64_t durian_handle_tag(uint32_t handle);

uint64_t durian_kernel_ticks(void);

uint64_t durian_kernel_time(void);

void durian_kernel_pause(bool paused);

bool durian_kernel_paused(void);
