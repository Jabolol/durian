#pragma once

#include <stdint.h>

static inline uint64_t join(uint32_t high, uint32_t low)
{
    return (uint64_t) high << 32 | low;
}

static inline uint64_t pointer_at(const uint32_t *registers)
{
    return join(registers[0] & 0xff, registers[1]);
}

static inline uint32_t bits(uint32_t value, uint32_t first, uint32_t count)
{
    return value >> first & (uint32_t) ((1ull << count) - 1);
}

static inline uint64_t align_up(uint64_t value, uint64_t alignment)
{
    return (value + alignment - 1) / alignment * alignment;
}

static inline uint32_t smaller(uint32_t left, uint32_t right)
{
    return left < right ? left : right;
}

static inline uint32_t larger(uint32_t left, uint32_t right)
{
    return left > right ? left : right;
}
