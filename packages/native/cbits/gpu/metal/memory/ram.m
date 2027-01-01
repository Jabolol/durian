#include <assert.h>
#include <pthread.h>

#include "durian/kernel/memory.h"
#import "gpu/metal/private.h"

static struct {
    pthread_mutex_t lock;
    uint64_t offset;
    uint64_t size;
    __strong id<MTLBuffer> buffer;
    __strong id<MTLResidencySet> residency;
} ready = {.lock = PTHREAD_MUTEX_INITIALIZER};

static uint32_t written[DURIAN_RAM_SIZE / DURIAN_PAGE_SIZE];

static id<MTLBuffer> share(void *bytes, uint64_t size)
{
    MTLResourceOptions options =
        MTLResourceStorageModeShared | MTLResourceHazardTrackingModeUntracked;
    id<MTLBuffer> buffer = [metal.device newBufferWithBytesNoCopy:bytes
                                                           length:size
                                                          options:options
                                                      deallocator:nil];
    assert(buffer && "failed to share memory with the gpu");
    return buffer;
}

void pages_create(void)
{
    uint64_t size;
    uint32_t *bytes = address_pages(&size);
    metal.pages = share(bytes, size);
    packet_object(ORDER_ADOPT, metal.pages);
    metal.pages_address = metal.pages.gpuAddress;
}

static void make_ready(uint64_t offset, uint64_t size)
{
    if (ready.offset == offset && ready.size == size) {
        return;
    }

    ready.offset = offset;
    ready.size = size;
    ready.buffer = share(durian_memory_ram() + offset, size);
    ready.residency = [metal.device
        newResidencySetWithDescriptor:[MTLResidencySetDescriptor new]
                                error:nil];
    [ready.residency addAllocation:ready.buffer];
    [ready.residency commit];
    [ready.residency requestResidency];
}

void ram_prepare(void)
{
    uint64_t offset;
    uint64_t size;
    pthread_mutex_lock(&ready.lock);
    if (address_window(&offset, &size)) {
        make_ready(offset, size);
    }
    pthread_mutex_unlock(&ready.lock);
}

static void adopt(uint64_t offset, uint64_t size)
{
    pthread_mutex_lock(&ready.lock);
    make_ready(offset, size);
    backend_submit();
    metal_discard(metal.ram);
    metal.ram = ready.buffer;
    packet_object(ORDER_ADOPT, metal.ram);
    pthread_mutex_unlock(&ready.lock);

    metal.ram_offset = offset;
    metal.ram_size = size;
    metal.ram_base = metal.ram.gpuAddress - offset;
    metal.epoch++;
}

void ram_follow(void)
{
    uint64_t offset;
    uint64_t size;
    if (address_window(&offset, &size)
        && (offset != metal.ram_offset || size != metal.ram_size)) {
        adopt(offset, size);
    }
}

void metal_ram_written(uint64_t offset, uint64_t size)
{
    uint64_t end = offset + size;
    for (uint64_t i = offset / DURIAN_PAGE_SIZE; i * DURIAN_PAGE_SIZE < end;
        i++) {
        written[i] = (uint32_t) metal.serial;
    }
    metal.epoch++;
}

static uint64_t last_write(uint64_t offset, uint64_t size)
{
    uint32_t serial = 0;
    uint64_t end = offset + size;
    for (uint64_t i = offset / DURIAN_PAGE_SIZE; i * DURIAN_PAGE_SIZE < end;
        i++) {
        serial = larger(serial, written[i]);
    }

    return serial;
}

bool metal_is_writing(uint64_t offset, uint64_t size)
{
    return last_write(offset, size) == metal.serial;
}

uint64_t backend_owed(uint64_t offset, uint64_t size)
{
    uint64_t serial = last_write(offset, size);
    return serial > metal_completed() ? serial : 0;
}

void backend_settle(uint64_t offset, uint64_t size)
{
    uint64_t serial = last_write(offset, size);
    if (serial >= metal.serial) {
        backend_submit();
    }
    backend_wait(serial);
}
