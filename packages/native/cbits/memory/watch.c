#include <assert.h>
#include <os/lock.h>
#include <string.h>

#include "durian/gpu/gpu.h"
#include "durian/kernel/memory.h"
#include "memory/space.h"

#define WATCH_PAGE  0x4000ull
#define WATCH_COUNT (DURIAN_RAM_SIZE / WATCH_PAGE)

enum page {
    PAGE_OPEN,
    PAGE_WATCHED,
    PAGE_OWED,
};

static struct {
    os_unfair_lock lock;
    uint8_t pages[WATCH_COUNT];
    uint32_t versions[WATCH_COUNT];
} watch;

static uint64_t page_after(uint64_t offset, uint64_t size)
{
    return (offset + size + WATCH_PAGE - 1) / WATCH_PAGE;
}

static bool has(uint64_t offset, uint64_t size, enum page page)
{
    uint64_t first = offset / WATCH_PAGE;
    return memchr(&watch.pages[first], page, page_after(offset, size) - first);
}

static void protect(uint64_t first, uint64_t last, enum page page)
{
    static const hv_memory_flags_t flags[] = {
        [PAGE_OPEN] = HV_MEMORY_READ | HV_MEMORY_WRITE | HV_MEMORY_EXEC,
        [PAGE_WATCHED] = HV_MEMORY_READ | HV_MEMORY_EXEC,
        [PAGE_OWED] = 0,
    };
    hv_return_t ret = hv_vm_protect(RAM_BASE + first * WATCH_PAGE,
        (last - first) * WATCH_PAGE, flags[page]);
    assert(ret == HV_SUCCESS && "failed to protect the ram");
}

static bool turns(enum page from, enum page to)
{
    return to == PAGE_WATCHED ? from == PAGE_OPEN : from != to;
}

static void change(uint64_t offset, uint64_t size, enum page page)
{
    uint64_t first = offset / WATCH_PAGE;
    uint64_t last = page_after(offset, size);
    os_unfair_lock_lock(&watch.lock);
    while (first < last) {
        uint64_t end = first;
        while (end < last && turns(watch.pages[end], page)) {
            watch.pages[end] = (uint8_t) page;
            watch.versions[end] += page == PAGE_OPEN;
            end++;
        }
        if (end > first) {
            protect(first, end, page);
        }
        first = end + 1;
    }
    os_unfair_lock_unlock(&watch.lock);
}

void durian_memory_watch(uint64_t offset, uint64_t size)
{
    if (has(offset, size, PAGE_OPEN)) {
        change(offset, size, PAGE_WATCHED);
    }
}

void durian_memory_owe(uint64_t offset, uint64_t size)
{
    change(offset, size, PAGE_OWED);
}

void durian_memory_settle(uint64_t offset, uint64_t size)
{
    if (has(offset, size, PAGE_OWED)) {
        durian_gpu_settle(offset, size);
    }
}

void *durian_memory_reach(uint64_t address, uint64_t size)
{
    uint8_t *pointer = durian_memory_pointer(address, size);
    if (pointer) {
        durian_memory_settle((uint64_t) (pointer - space.ram), size);
    }

    return pointer;
}

void durian_memory_touch(uint64_t offset, uint64_t size)
{
    if (has(offset, size, PAGE_WATCHED) || has(offset, size, PAGE_OWED)) {
        change(offset, size, PAGE_OPEN);
    }
}

uint64_t durian_memory_version(uint64_t offset, uint64_t size)
{
    uint64_t version = 0;
    uint64_t last = page_after(offset, size);
    for (uint64_t page = offset / WATCH_PAGE; page < last; page++) {
        version += watch.versions[page];
    }

    return version;
}

bool machine_unwatch(uint64_t address)
{
    uint64_t offset = address - RAM_BASE;
    if (offset >= DURIAN_RAM_SIZE) {
        return false;
    }

    offset -= offset % WATCH_PAGE;
    durian_memory_settle(offset, WATCH_PAGE);
    change(offset, WATCH_PAGE, PAGE_OPEN);
    return true;
}
