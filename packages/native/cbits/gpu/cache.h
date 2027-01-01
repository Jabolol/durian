#pragma once

#import <Foundation/Foundation.h>

#include "gpu/hash.h"

#define CACHE_COUNT 0x1000

struct cache {
    uint64_t hashes[CACHE_COUNT];
    __strong id objects[CACHE_COUNT];
};

static inline __strong id *cache_slot(
    struct cache *cache, const void *key, size_t size)
{
    uint64_t hash = hash_bytes(key, size, 1) | 1;
    uint32_t index = (uint32_t) (hash >> 1) % CACHE_COUNT;
    while (cache->hashes[index] && cache->hashes[index] != hash) {
        index = (index + 1) % CACHE_COUNT;
    }

    cache->hashes[index] = hash;
    return &cache->objects[index];
}
