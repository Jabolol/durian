#pragma once

#include "gpu/metal/metal.h"
#include "gpu/texture/image.h"

struct view {
    MTLPixelFormat pixel;
    MTLTextureType type;
    MTLTextureSwizzleChannels swizzle;
    uint16_t level;
    uint16_t levels;
    uint16_t layer;
    uint16_t layers;
    uint32_t padding;
};

struct part {
    struct level level;
    uint64_t order;
    uint64_t inner;
    uint64_t outer;
};

struct texture {
    struct image image;
    struct part parts[LEVEL_LIMIT];
    __strong id<MTLTexture> metal;
    uint64_t generation;
    uint64_t version;
    uint64_t checked;
    uint64_t used;
    struct cached_view *views;
    uint32_t dirty;
    uint32_t stale;
    uint32_t fresh;
    bool shown;
};

struct placement {
    struct texture *texture;
    uint32_t level;
    uint32_t layer;
};

extern uint64_t textures_generation;

struct placement texture_find(const struct image *image, bool target);
bool texture_ahead(const struct image *image);
void texture_allow(struct texture *texture, MTLTextureUsage usage);
void texture_refresh(
    struct texture *texture, uint32_t first, uint32_t count, bool overwritten);
void texture_written(struct texture *texture, uint32_t level);
id<MTLTexture> texture_view(struct texture *texture, struct view view);
id<MTLTexture> placement_view(struct placement place,
    const struct image *image, MTLTextureSwizzleChannels swizzle);

void textures_flush(uint64_t offset, uint64_t size);
void textures_invalidate(uint64_t offset, uint64_t size);
