#pragma once

#include <stdint.h>

#include "memory/machine.h"

#define RAM_BASE       0x100000000ull
#define KERNEL_BASE    0x40000000ull
#define KERNEL_SIZE    0x4000000ull
#define KERNEL_ADDRESS 0xffffff8000000000ull

struct core_block {
    uint64_t next;
    uint64_t flush;
    uint64_t pad[6];
};

_Static_assert(offsetof(struct core_block, flush) == CORE_FLUSH, "flush");

struct space {
    uint8_t *ram;
    uint8_t *kernel;
    uint32_t *frames;
    uint64_t *user_root;
    uint64_t *kernel_root;
};

extern struct space space;

extern const uint8_t durian_vectors[];
extern const uint8_t durian_vectors_end[];
extern const uint8_t durian_resume[];

static inline uint64_t kernel_offset(const void *pointer)
{
    return (uint64_t) ((const uint8_t *) pointer - space.kernel);
}

struct core_block *core_block(uint32_t core);
void tables_create(void);
