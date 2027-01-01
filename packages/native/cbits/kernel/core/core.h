#pragma once

#include <dispatch/dispatch.h>
#include <pthread.h>

#include "kernel/schedule/thread.h"
#include "memory/machine.h"

#define PRIORITY_COUNT 64

struct core {
    hv_vcpu_t cpu;
    hv_vcpu_exit_t *exit;
    pthread_t host;
    struct thread *selected;
    bool in_guest;
    bool idle;
    uint64_t lag;
    dispatch_semaphore_t wake;
    uint64_t ready_mask;
    struct list ready[PRIORITY_COUNT];
};

void cores_create(void);
void core_kick(struct core *core);
void print_backtrace(const struct context *context);
void crash(struct thread *thread, const char *reason);
