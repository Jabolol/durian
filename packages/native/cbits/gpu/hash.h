#pragma once

#include <stddef.h>
#include <stdint.h>
#include <string.h>

static inline uint64_t hash_mix(uint64_t left, uint64_t right)
{
    __uint128_t product = (__uint128_t) left * right;
    return (uint64_t) product ^ (uint64_t) (product >> 64);
}

static inline uint64_t hash_bytes(const void *data, size_t size, uint64_t seed)
{
    const uint8_t *at = data;
    uint64_t hash = seed ^ size ^ 0x9e3779b97f4a7c15ull;
    for (; size >= 8; size -= 8, at += 8) {
        uint64_t word;
        memcpy(&word, at, 8);
        hash = hash_mix(hash ^ word, 0xe7037ed1a0b428dbull);
    }

    uint64_t rest = 0;
    memcpy(&rest, at, size);
    return hash_mix(hash ^ rest, 0xa0761d6478bd642full);
}

static inline void **hash_slot(
    void **table, uint32_t count, uint64_t hash, const void *key, size_t size)
{
    uint32_t index = (uint32_t) hash % count;
    while (table[index]) {
        const uint64_t *entry = table[index];
        if (*entry == hash && !memcmp(entry + 1, key, size)) {
            break;
        }
        index = (index + 1) % count;
    }

    return &table[index];
}
