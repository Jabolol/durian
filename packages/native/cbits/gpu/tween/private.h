#pragma once

#include "gpu/hash.h"
#import "gpu/stream/encode/encoder.h"
#import "gpu/tween/tween.h"

struct entry {
    uint64_t key;
    uint32_t place;
};

extern uint32_t tween_turn;
extern bool tween_resting;

extern struct packets {
    struct packet *list;
    uint32_t count;
    uint32_t limit;
    const struct pipeline *pipeline;
    bool quad;
    bool shadow;
    bool skipping;
} packets;

struct packet *packet_append(const struct packet *packet);
void packet_address(const struct packet *packet);
void packet_texture(const struct packet *packet);
void packet_draw(const struct packet *packet);

void frames_encode(void);
void frames_forget(void);
void frames_advance(void);
bool frame_draw(uint64_t key);
void frame_use(struct segment range, uint32_t packet, bool shadow);

struct twin {
    __strong id<MTLTexture> original;
    __strong id<MTLTexture> texture;
    uint32_t used;
    uint32_t since;
    bool halfway;
    bool stale;
    bool screen;
    bool waiting;
};

extern uint32_t twin_generation;
struct twin *twin_of(const void *base);
void twin_bury(id<MTLTexture> texture);
void graves_empty(void);
id<MTLTexture> twin_view(uint64_t resource);
void twins_encode(void);
void twins_spoil(void);
void twins_advance(void);
bool twin_follow(id<MTLTexture> view);
id<MTLTexture> twin_target(id<MTLTexture> view);
MTLResourceID twin_resource(MTLResourceID texture);
void twin_spoil(id<MTLTexture> texture);
void twin_forget(const void *base);
void sight_add(id<MTLTexture> view);
void sights_remove(const void *base);

static inline id<MTLTexture> base_of(id<MTLTexture> view)
{
    return view.parentTexture ? view.parentTexture : view;
}

static inline uint64_t mix(uint64_t left, uint64_t right)
{
    return hash_mix(
        left ^ 0x9e3779b97f4a7c15ull, right ^ 0xd1b54a32d192ed03ull);
}

static inline struct entry *find(
    struct entry *table, uint32_t size, uint64_t key)
{
    uint32_t index = (uint32_t) mix(key, 0) % size;
    while (table[index].place && table[index].key != key) {
        index = (index + 1) % size;
    }

    return &table[index];
}
