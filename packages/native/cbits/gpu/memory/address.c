#include "gpu/memory/address.h"

#include <assert.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include "durian/kernel/memory.h"
#include "gpu/gpu.h"
#include "gpu/metal/backend.h"

#define PAGE_BYTES     0x1000ull
#define BIG_PAGE_BYTES 0x10000ull
#define ADDRESS_LIMIT  (1ull << 40)
#define FRAME_COUNT    (ADDRESS_LIMIT / PAGE_BYTES)
#define TABLE_BYTES    (ADDRESS_LIMIT / BIG_PAGE_BYTES * sizeof(uint32_t))
#define WINDOW_STEP    0x10000000ull

static struct {
    os_unfair_lock lock;
    _Atomic uint32_t *frames;
    uint32_t *pages;
    uint64_t first;
    uint64_t last;
} mapping = {.lock = OS_UNFAIR_LOCK_INIT, .first = UINT64_MAX};

void address_create(void)
{
    mapping.frames = calloc(FRAME_COUNT, sizeof(uint32_t));
    mapping.pages = aligned_alloc(0x4000, TABLE_BYTES);
    assert(mapping.frames && mapping.pages && "failed to reserve gpu tables");
    memset(mapping.pages, 0xff, TABLE_BYTES);
}

static uint32_t frame_at(uint64_t address)
{
    return atomic_load_explicit(
        &mapping.frames[address / PAGE_BYTES], memory_order_relaxed);
}

bool address_offset(uint64_t address, uint64_t *offset)
{
    if (address >= ADDRESS_LIMIT) {
        return false;
    }

    uint32_t frame = frame_at(address);
    *offset = (frame - 1ull) * PAGE_BYTES + address % PAGE_BYTES;
    return frame != 0;
}

struct span address_span(uint64_t address, uint64_t size)
{
    struct span span = {0};
    if (!address_offset(address, &span.offset)) {
        return span;
    }

    uint32_t frame = frame_at(address);
    uint64_t length = PAGE_BYTES - address % PAGE_BYTES;
    while (length < size && address + length < ADDRESS_LIMIT
        && frame_at(address + length) == ++frame) {
        length += PAGE_BYTES;
    }

    span.bytes = durian_memory_ram() + span.offset;
    span.size = length < size ? length : size;
    return span;
}

void address_read(uint64_t address, void *out, uint64_t size)
{
    uint8_t *target = out;
    for (uint64_t end = address + size; address < end;) {
        struct span span = address_span(address, end - address);
        if (!span.size) {
            memset(target, 0, end - address);
            return;
        }

        backend_settle(span.offset, span.size);
        memcpy(target, span.bytes, span.size);
        address += span.size;
        target += span.size;
    }
}

static void include(uint64_t offset, uint64_t size)
{
    uint64_t end = offset + size;
    mapping.first = offset < mapping.first ? offset : mapping.first;
    mapping.last = end > mapping.last ? end : mapping.last;
}

void address_include(uint64_t offset, uint64_t size)
{
    os_unfair_lock_lock(&mapping.lock);
    include(offset, size);
    os_unfair_lock_unlock(&mapping.lock);
}

static void change(uint64_t address, uint64_t guest_address, uint64_t size)
{
    os_unfair_lock_lock(&mapping.lock);
    for (uint64_t at = 0; at < size; at += PAGE_BYTES) {
        uint32_t frame = 0;
        uint64_t offset;
        if (durian_memory_offset(guest_address + at, &offset)) {
            include(offset, PAGE_BYTES);
            frame = (uint32_t) (offset / PAGE_BYTES) + 1;
        }
        atomic_store_explicit(&mapping.frames[(address + at) / PAGE_BYTES],
            frame, memory_order_relaxed);
        if ((address + at) % BIG_PAGE_BYTES < PAGE_BYTES) {
            mapping.pages[(address + at) / BIG_PAGE_BYTES] = frame - 1;
        }
    }
    os_unfair_lock_unlock(&mapping.lock);
}

void durian_gpu_map(
    uint64_t gpu_address, uint64_t guest_address, uint64_t size)
{
    assert(gpu_address + size <= ADDRESS_LIMIT && "gpu address out of range");
    for (uint64_t at = 0; at < size; at += PAGE_BYTES) {
        uint64_t offset;
        if (durian_memory_offset(guest_address + at, &offset)) {
            durian_memory_settle(offset, PAGE_BYTES);
        }
    }
    change(gpu_address, guest_address, size);
    ram_prepare();
}

void durian_gpu_unmap(uint64_t gpu_address, uint64_t size)
{
    assert(gpu_address + size <= ADDRESS_LIMIT && "gpu address out of range");
    for (uint64_t at = 0; at < size;) {
        struct span span = address_span(gpu_address + at, size - at);
        if (span.size) {
            fifo_evict(span.offset, span.size);
        }
        at += span.size ? span.size : PAGE_BYTES;
    }
    change(gpu_address, DURIAN_ADDRESS_SPACE, size);
}

bool address_window(uint64_t *offset, uint64_t *size)
{
    os_unfair_lock_lock(&mapping.lock);
    uint64_t first = mapping.first / WINDOW_STEP * WINDOW_STEP;
    uint64_t last = align_up(mapping.last, WINDOW_STEP);
    os_unfair_lock_unlock(&mapping.lock);
    *offset = first;
    *size = (last < DURIAN_RAM_SIZE ? last : DURIAN_RAM_SIZE) - first;
    return last > first;
}

uint32_t *address_pages(uint64_t *size)
{
    *size = TABLE_BYTES;
    return mapping.pages;
}
