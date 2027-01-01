#include <string.h>

#include "durian/kernel/kernel.h"
#include "durian/kernel/memory.h"
#include "gpu/draw/state.h"
#include "gpu/metal/backend.h"

#define ACQUIRE_EQUAL   0x01
#define ACQUIRE_GREATER 0x04
#define CLOCK_DIVISOR   256

void semaphore_release(uint64_t address, uint32_t payload, bool timestamp)
{
    threed_flush();
    backend_after((struct action) {
        .address = address,
        .payload = payload,
        .timestamp = timestamp,
    });
}

static bool satisfied(uint32_t current, uint32_t value, uint32_t operation)
{
    switch (operation) {
        case ACQUIRE_EQUAL: return current == value;
        case ACQUIRE_GREATER: return (int32_t) (current - value) >= 0;
        default: return (current & value) != 0;
    }
}

static uint8_t *semaphore_at(uint64_t address, uint64_t size, bool written)
{
    struct span span = address_span(address, size);
    if (span.size < size) {
        gpu_report("semaphore at %#llx is not mapped", address);
        return NULL;
    }
    if (written) {
        durian_memory_touch(span.offset, size);
    }

    return span.bytes;
}

bool semaphore_reached(uint64_t address, uint32_t value, uint32_t operation)
{
    const struct action *release = backend_releasing(address);
    if (release && satisfied((uint32_t) release->payload, value, operation)) {
        return true;
    }

    uint32_t *word = (uint32_t *) semaphore_at(address, 4, false);
    return !word
        || satisfied(
            __atomic_load_n(word, __ATOMIC_ACQUIRE), value, operation);
}

void semaphore_write(const struct action *action)
{
    uint64_t payload =
        action->payload + report_sum(action->first, action->last);
    uint8_t *bytes =
        semaphore_at(action->address, action->timestamp ? 16 : 4, true);
    if (bytes && action->timestamp) {
        uint64_t ticks = durian_kernel_time() / CLOCK_DIVISOR;
        memcpy(bytes + 8, &ticks, sizeof(ticks));
        __atomic_store_n((uint64_t *) bytes, payload, __ATOMIC_RELEASE);
    } else if (bytes) {
        __atomic_store_n(
            (uint32_t *) bytes, (uint32_t) payload, __ATOMIC_RELEASE);
    }
}
