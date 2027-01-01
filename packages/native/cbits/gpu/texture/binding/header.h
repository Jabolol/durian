#pragma once

#import "gpu/texture/binding.h"
#import "gpu/texture/texture.h"

#define IDENTITY_COUNT 32

enum dimension {
    DIMENSION_LINE,
    DIMENSION_PLANE,
    DIMENSION_VOLUME,
    DIMENSION_CUBE,
    DIMENSION_TEXELS,
    DIMENSION_SAMPLES,
};

enum access {
    ACCESS_SAMPLED,
    ACCESS_READ,
    ACCESS_WRITE,
    ACCESS_BOTH,
};

struct words {
    uint32_t at[8];
};

struct header {
    struct words words;
    uint64_t epoch;
    uint64_t generation;
    struct texture *texture;
    __strong id<MTLTexture> texels;
    uint64_t texels_base;
    struct image image;
    uint32_t level;
    uint32_t layer;
    uint32_t first_level;
    uint32_t view_levels;
    uint32_t first_layer;
    uint32_t view_layers;
    uint32_t identified;
    MTLResourceID identities[IDENTITY_COUNT];
    uint8_t dimension;
    bool layered;
    bool buffer;
    bool valid;
};

bool words_read(struct words *words, uint64_t pool, uint32_t index);
void headers_choose(uint64_t pool, uint32_t count);
struct header *header_at(uint32_t index);
void header_describe(struct header *header);
MTLResourceID header_identity(
    struct header *header, const struct durian_shader_texture *use);

MTLResourceID sampler_at(uint64_t pool, uint32_t index);
