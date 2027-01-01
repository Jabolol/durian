#include <assert.h>
#include <stdlib.h>
#include <string.h>

#include "durian/kernel/memory.h"
#include "gpu/hash.h"
#import "gpu/metal/metal.h"
#import "gpu/shader/program.h"

#define PROGRAM_LIMIT 0x4000
#define PLACE_COUNT   0x1000
#define SELF_BRANCH   0xe2400fffff87000full
#define SELF_BRANCH_2 0xe2400fffff07000full

struct place {
    uint64_t address;
    uint64_t offset;
    uint64_t version;
    uint64_t epoch;
    uint32_t program;
};

static struct {
    struct program programs[PROGRAM_LIMIT];
    uint32_t count;
    struct place places[PLACE_COUNT];
} store;

uint32_t program_measure(const uint8_t *code, uint32_t limit)
{
    for (uint32_t at = PROGRAM_HEADER; at + 8 <= limit; at += 8) {
        uint64_t word;
        memcpy(&word, code + at, 8);
        if ((word == SELF_BRANCH || word == SELF_BRANCH_2)
            && (at - PROGRAM_HEADER) % 32) {
            return at + 8;
        }
    }

    return limit;
}

const struct program *program_at(uint32_t id)
{
    return &store.programs[id - 1];
}

static uint32_t intern(const uint8_t *code, uint32_t size)
{
    uint64_t hash = hash_bytes(code, size, 0);
    for (uint32_t i = 0; i < store.count; i++) {
        if (store.programs[i].hash == hash && store.programs[i].size == size) {
            return i + 1;
        }
    }

    assert(store.count < PROGRAM_LIMIT && "too many programs");
    uint8_t *copy = malloc(size);
    assert(copy && "failed to keep a program");
    memcpy(copy, code, size);
    store.programs[store.count++] = (struct program) {hash, size, copy};
    return store.count;
}

static bool is_current(struct place *place, uint64_t address)
{
    if (place->address != address || !place->program) {
        return false;
    }
    if (place->epoch == metal.epoch) {
        return true;
    }

    uint64_t offset;
    if (!address_offset(address, &offset) || offset != place->offset
        || durian_memory_version(offset, program_at(place->program)->size)
            != place->version) {
        return false;
    }

    place->epoch = metal.epoch;
    return true;
}

uint32_t program_find(uint64_t address)
{
    struct place *place = &store.places[(address >> 6) % PLACE_COUNT];
    if (is_current(place, address)) {
        return place->program;
    }

    struct span span = address_span(address, CODE_LIMIT);
    if (span.size < PROGRAM_HEADER) {
        gpu_report("program at %#llx is not mapped", address);
        return 0;
    }

    backend_settle(span.offset, span.size);
    uint32_t size = program_measure(span.bytes, (uint32_t) span.size);
    uint64_t version = durian_memory_version(span.offset, size);
    durian_memory_watch(span.offset, size);
    *place = (struct place) {
        .address = address,
        .offset = span.offset,
        .version = version,
        .epoch = metal.epoch,
        .program = intern(span.bytes, size),
    };
    return place->program;
}
