#pragma once

#import "gpu/texture/cache/cache.h"

struct plane {
    struct block block;
    uint32_t line;
};

struct staged {
    struct plane packed;
    struct plane depth;
    struct plane stencil;
};

void texture_stage(
    const struct texture *texture, uint32_t mask, struct staged *staged);
void texture_load(const struct texture *texture, uint32_t mask, bool early);
void texture_store(const struct texture *texture, uint32_t level);

static inline bool is_converted(const struct image *image)
{
    return image->format.packing > DEPTH_DIRECT;
}

static inline bool is_linear(const struct image *image)
{
    return image->pitch && !is_converted(image);
}
