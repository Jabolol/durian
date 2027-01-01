#include <assert.h>
#include <pthread.h>
#include <stdatomic.h>

#include "durian/host/host.h"
#import "gpu/metal/private.h"

#define ACTION_LIMIT 4096
#define STUCK_PERIOD 10000

struct batch {
    struct action actions[ACTION_LIMIT];
    uint32_t action_count;
    uint64_t serial;
    uint64_t upload_end;
    bool recording;
};

static struct {
    struct batch list[BATCH_COUNT];
    _Atomic uint32_t submitted;
    _Atomic uint32_t finished;
    dispatch_semaphore_t committed;
    dispatch_semaphore_t retired;
} batches;

static struct batch *current(void)
{
    return &batches.list[atomic_load(&batches.submitted) % BATCH_COUNT];
}

uint64_t metal_completed(void)
{
    return metal.committed.signaledValue;
}

void metal_await(id<MTLSharedEvent> event, uint64_t value)
{
    while (event.signaledValue < value) {
        if (![event waitUntilSignaledValue:value timeoutMS:STUCK_PERIOD]) {
            gpu_report("the host gpu is stuck at %llu, waiting for %llu",
                event.signaledValue, value);
        }
    }
}

void backend_wait(uint64_t serial)
{
    metal_await(metal.committed, serial);
}

static void wait_retired(void)
{
    dispatch_semaphore_wait(
        batches.retired, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_MSEC));
}

void metal_record(void)
{
    current()->recording = true;
}

void backend_after(struct action action)
{
    if (current()->action_count == ACTION_LIMIT) {
        backend_submit();
    }

    struct batch *batch = current();
    batch->actions[batch->action_count++] = action;
}

const struct action *backend_releasing(uint64_t address)
{
    uint32_t first = atomic_load(&batches.finished);
    for (uint32_t i = atomic_load(&batches.submitted) + 1; i-- != first;) {
        const struct batch *batch = &batches.list[i % BATCH_COUNT];
        for (uint32_t j = batch->action_count; j-- > 0;) {
            const struct action *action = &batch->actions[j];
            if (!action->syncpoint && action->address == address) {
                return action;
            }
        }
    }

    return NULL;
}

static void send(struct batch *batch)
{
    if (batch->recording) {
        batch->recording = false;
        packet_next(ORDER_COMMIT)->serial = metal.serial++;
        packet_publish();
    }
    batch->serial = metal.serial - 1;
    batch->upload_end = uploads_end();

    uint32_t next = atomic_load(&batches.submitted) + 1;
    atomic_store(&batches.submitted, next);
    dispatch_semaphore_signal(batches.committed);
    while (next - atomic_load(&batches.finished) >= BATCH_COUNT) {
        wait_retired();
    }
}

void backend_submit(void)
{
    @autoreleasepool {
        pass_end();
        metal_end_compute();
        struct batch *batch = current();
        if (batch->recording || batch->action_count) {
            send(batch);
        }
    }
}

void backend_finish(void)
{
    backend_submit();
    while (atomic_load(&batches.finished) != atomic_load(&batches.submitted)) {
        wait_retired();
    }
}

void metal_retire(void)
{
    backend_submit();
    uint32_t finished = atomic_load(&batches.finished);
    if (finished != atomic_load(&batches.submitted)) {
        backend_wait(batches.list[finished % BATCH_COUNT].serial);
        wait_retired();
    }
}

static void complete(struct batch *batch)
{
    @autoreleasepool {
        backend_wait(batch->serial);
    }
    for (uint32_t i = 0; i < batch->action_count; i++) {
        const struct action *action = &batch->actions[i];
        if (action->syncpoint) {
            syncpoint_finish(action->id);
        } else {
            semaphore_write(action);
        }
    }

    batch->action_count = 0;
    uploads_release(batch->upload_end);
    atomic_fetch_add(&batches.finished, 1);
    dispatch_semaphore_signal(batches.retired);
    fifo_wake();
}

static void completion_main(void)
{
    durian_host_thread("durian gpu done");
    for (uint32_t i = 0;; i++) {
        dispatch_semaphore_wait(batches.committed, DISPATCH_TIME_FOREVER);
        complete(&batches.list[i % BATCH_COUNT]);
    }
}

void batches_create(void)
{
    metal.committed = [metal.device newSharedEvent];
    metal.queue = [metal.device newMTL4CommandQueue];
    assert(metal.queue && "failed to create the command queue");
    metal.residency = [metal.device
        newResidencySetWithDescriptor:[MTLResidencySetDescriptor new]
                                error:nil];
    assert(metal.residency && "failed to create the residency set");
    [metal.queue addResidencySet:metal.residency];
    batches.committed = dispatch_semaphore_create(0);
    batches.retired = dispatch_semaphore_create(0);
    durian_host_spawn(completion_main);
}
