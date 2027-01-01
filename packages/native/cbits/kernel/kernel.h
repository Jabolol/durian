#pragma once

#include <os/lock.h>
#include <stdatomic.h>

#include "durian/kernel/kernel.h"
#include "durian/kernel/memory.h"
#include "kernel/core/core.h"
#include "kernel/schedule/thread.h"

#define THREAD_COUNT     512
#define BUCKET_COUNT     64
#define SPIN_NANOSECONDS 20000
#define LOCK_CONTENDED   0x40000000u

struct kernel {
    os_unfair_lock lock;
    bool stopping;
    bool trace;
    int32_t default_core;
    struct core cores[CORE_COUNT];
    struct thread threads[THREAD_COUNT];
    uint64_t blocks_address;
    uint64_t next_thread_id;
    struct object process;
    struct list keys[BUCKET_COUNT];
    struct list addresses[BUCKET_COUNT];
};

extern struct kernel kernel;

static inline void kernel_lock(void)
{
    os_unfair_lock_lock(&kernel.lock);
}

static inline void kernel_unlock(void)
{
    os_unfair_lock_unlock(&kernel.lock);
}

static inline _Atomic uint32_t *guest_word(uint64_t address)
{
    return address & 3 ? NULL : durian_memory_pointer(address, 4);
}

uint64_t clock_lag(void);

void request_post(
    struct thread *thread, uint32_t kind, uint32_t number, uint64_t tag);

struct list *bucket(struct list *lists, uint64_t address);
struct thread *best_waiter(const struct list *list, uint64_t address);
