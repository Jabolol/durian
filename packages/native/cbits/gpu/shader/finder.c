#include <assert.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "durian/gpu/shader.h"
#include "durian/host/host.h"
#include "durian/kernel/memory.h"
#include "gpu/gpu.h"
#include "gpu/hash.h"

#define FINDER_PAGE   0x4000ull
#define SLICE_BYTES   0x4000000ull
#define SLICE_PAGES   (SLICE_BYTES / FINDER_PAGE)
#define PLACE_STEP    0x100ull
#define PLACE_START   0x30ull
#define PLACES        (DURIAN_RAM_SIZE / PLACE_STEP)
#define SAMPLE_BYTES  0x90
#define CANDIDATES    0x1000
#define HEADER_VERTEX 0x461
#define HEADER_PIXEL  0x1462
#define SEARCH_TIME   3000000000ull
#define SEARCH_BYTES  0x100000
#define BURST_TIME    500000000ull

struct candidate {
    uint64_t offset;
    uint64_t hash;
    uint32_t size;
};

static struct {
    uint32_t *marks;
    struct candidate candidates[CANDIDATES];
    uint32_t count;
    char present[SLICE_PAGES];
    _Atomic uint64_t until;
    _Atomic uint64_t arrived;
    _Atomic uint64_t burst;
    dispatch_semaphore_t wake;
} finder;

static uint32_t sample_of(const uint8_t *code)
{
    return (uint32_t) hash_bytes(code, SAMPLE_BYTES, 0) | 1;
}

static void visit(uint64_t offset)
{
    const uint8_t *code = durian_memory_ram() + offset;
    uint32_t kind = *(const uint32_t *) code & 0x3fff;
    if ((kind != HEADER_VERTEX && kind != HEADER_PIXEL)
        || offset > DURIAN_RAM_SIZE - CODE_LIMIT
        || finder.marks[offset / PLACE_STEP] == sample_of(code)) {
        return;
    }

    uint32_t size = program_measure(code, CODE_LIMIT);
    if (size == CODE_LIMIT) {
        finder.marks[offset / PLACE_STEP] = sample_of(code);
    } else if (finder.count < CANDIDATES) {
        finder.candidates[finder.count++] =
            (struct candidate) {offset, hash_bytes(code, size, 0), size};
    }
}

static void take_steady(void)
{
    for (uint32_t i = 0; i < finder.count; i++) {
        const struct candidate *candidate = &finder.candidates[i];
        const uint8_t *code = durian_memory_ram() + candidate->offset;
        if (hash_bytes(code, candidate->size, 0) == candidate->hash) {
            finder.marks[candidate->offset / PLACE_STEP] = sample_of(code);
            half_prepare(code, candidate->size);
        }
    }
    finder.count = 0;
}

static void search_slice(uint64_t start)
{
    int ret =
        mincore(durian_memory_ram() + start, SLICE_BYTES, finder.present);
    assert(ret == 0 && "failed to ask for the pages in use");
    for (uint64_t i = 0; i < SLICE_PAGES; i++) {
        bool present = finder.present[i] & MINCORE_INCORE;
        for (uint64_t at = 0; present && at < FINDER_PAGE; at += PLACE_STEP) {
            visit(start + i * FINDER_PAGE + at + PLACE_START);
        }
    }
}

static void search(void)
{
    for (uint64_t at = 0; at < DURIAN_RAM_SIZE; at += SLICE_BYTES) {
        search_slice(at);
    }
    take_steady();
}

static void finder_main(void)
{
    durian_host_thread("durian finder");
    pthread_set_qos_class_self_np(QOS_CLASS_USER_INITIATED, 0);
    while (true) {
        if (durian_host_time() > atomic_load(&finder.until)) {
            dispatch_semaphore_wait(finder.wake, DISPATCH_TIME_FOREVER);
        }
        uint64_t begun = durian_host_time();
        search();
        usleep((useconds_t) ((durian_host_time() - begun) / 1000));
    }
}

void durian_shader_search(uint64_t arrived)
{
    uint64_t now = durian_host_time();
    if (now > atomic_load(&finder.burst) + BURST_TIME) {
        atomic_store(&finder.burst, now);
        atomic_store(&finder.arrived, 0);
    }
    if (atomic_fetch_add(&finder.arrived, arrived) + arrived < SEARCH_BYTES) {
        return;
    }

    if (now > atomic_exchange(&finder.until, now + SEARCH_TIME)) {
        dispatch_semaphore_signal(finder.wake);
    }
}

void finder_create(void)
{
    finder.marks = mmap(NULL, PLACES * sizeof(uint32_t),
        PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE | MAP_NORESERVE, -1, 0);
    assert(finder.marks != MAP_FAILED && "failed to reserve the marks");
    finder.wake = dispatch_semaphore_create(0);
    durian_host_spawn(finder_main);
}
