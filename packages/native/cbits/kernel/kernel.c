#include "kernel/kernel.h"

#include <assert.h>

#include "durian/host/host.h"
#include "durian/window/power.h"

#define APPLICATION_CORES 0x7ull
#define REQUEST_COUNT     1024

struct kernel kernel;

static struct {
    struct durian_request ring[REQUEST_COUNT];
    uint32_t head;
    uint32_t tail;
    dispatch_semaphore_t ready;
} requests;

void durian_kernel_create(
    uint64_t blocks_address, uint64_t blocks_offset, bool trace)
{
    durian_memory_map(blocks_address, blocks_offset,
        THREAD_COUNT * BLOCK_BYTES, DURIAN_READ | DURIAN_WRITE);

    kernel.trace = trace;
    kernel.blocks_address = blocks_address;
    kernel.next_thread_id = 1;
    kernel.process = (struct object) {.kind = OBJECT_PROCESS, .references = 1};
    requests.ready = dispatch_semaphore_create(0);
}

uint32_t durian_kernel_prepare(
    uint64_t entry, uint64_t stack, int32_t priority, int32_t core)
{
    kernel_lock();
    kernel.default_core = core;
    struct thread *thread = thread_spawn(entry, 0, stack, priority, core);
    thread->affinity = APPLICATION_CORES;
    uint32_t handle = handle_add(&thread->object);
    kernel_unlock();

    return handle;
}

void durian_kernel_start(uint32_t handle, uint64_t first, uint64_t second)
{
    kernel_lock();
    struct thread *thread = handle_thread(NULL, handle);
    thread->x[0] = first;
    thread->x[1] = second;
    thread_ready(thread);
    schedule();
    kernel_unlock();

    timers_create();
    cores_create();
}

void durian_kernel_stop(void)
{
    kernel_lock();
    if (!kernel.stopping) {
        kernel.stopping = true;
        for (int32_t i = 0; i < CORE_COUNT; i++) {
            core_kick(&kernel.cores[i]);
        }
        request_post(NULL, DURIAN_REQUEST_STOP, 0, 0);
    }
    kernel_unlock();
}

void durian_kernel_destroy(void)
{
    durian_kernel_stop();
    timers_destroy();
    for (int32_t i = 0; i < CORE_COUNT; i++) {
        pthread_join(kernel.cores[i].host, NULL);
    }
}

void request_post(
    struct thread *thread, uint32_t kind, uint32_t number, uint64_t tag)
{
    assert(requests.tail - requests.head < REQUEST_COUNT
        && "too many waiting requests");
    requests.ring[requests.tail++ % REQUEST_COUNT] = (struct durian_request) {
        .kind = kind,
        .number = number,
        .tag = tag,
        .registers = thread ? thread->x : NULL,
        .message = thread ? thread->block : NULL,
        .thread = thread,
    };
    if (thread) {
        thread_block(thread, THREAD_BLOCKED, FOREVER);
    }
    dispatch_semaphore_signal(requests.ready);
}

void durian_request_next(struct durian_request *request)
{
    uint64_t until = durian_host_time() + durian_power_spin(SPIN_NANOSECONDS);
    while (__atomic_load_n(&requests.tail, __ATOMIC_RELAXED) == requests.head
        && durian_host_time() < until) {
        __builtin_arm_yield();
    }

    dispatch_semaphore_wait(requests.ready, DISPATCH_TIME_FOREVER);
    kernel_lock();
    *request = requests.ring[requests.head++ % REQUEST_COUNT];
    kernel_unlock();
}

void durian_request_finish(struct thread *thread)
{
    kernel_lock();
    thread_wake(thread, thread->x[0]);
    schedule();
    kernel_unlock();
}
