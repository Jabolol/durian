#pragma once

#include "kernel/object/object.h"
#include "memory/machine.h"

#define BLOCK_BYTES 0x200
#define WAIT_LIMIT  64
#define FOREVER     UINT64_MAX

enum thread_state {
    THREAD_CREATED,
    THREAD_READY,
    THREAD_BLOCKED,
    THREAD_SLEEPING,
    THREAD_WAITING,
    THREAD_DEAD,
};

struct thread {
    struct object object;
    struct context *context;
    uint64_t *x;
    uint8_t *block;
    uint64_t id;

    enum thread_state state;
    bool paused;
    bool active;
    bool cancelled;
    int32_t base_priority;
    int32_t priority;
    int32_t core;
    int32_t ideal_core;
    int32_t timer;
    uint64_t affinity;

    uint64_t wait_address;
    uint64_t wait_lock;
    uint32_t wait_tag;
    struct thread *lock_owner;
    struct list lock_waiters;
    struct node nodes[WAIT_LIMIT];
};

void list_append(struct list *list, struct thread *thread, uint32_t index);
void list_remove(struct node *node);

void ready_insert(struct thread *thread);
void ready_remove(struct thread *thread);
void schedule(void);

struct thread *thread_spawn(uint64_t entry, uint64_t argument, uint64_t stack,
    int32_t priority, int32_t core);
void thread_ready(struct thread *thread);
void thread_block(
    struct thread *thread, enum thread_state state, uint64_t timeout);
void thread_wake(struct thread *thread, uint64_t result);
void thread_yield(struct thread *thread);
void thread_refresh_priority(struct thread *thread);

void timers_create(void);
void timers_destroy(void);
void timers_wake(void);
void timer_start(struct thread *thread, uint64_t timeout);
void timer_remove(struct thread *thread);
