#pragma once

#include "gpu/texture/format.h"

#define LEVEL_LIMIT 15

struct image {
    uint64_t offset;
    uint64_t layer_stride;
    uint64_t size;
    struct format format;
    uint32_t width;
    uint32_t height;
    uint32_t depth;
    uint32_t layers;
    uint32_t levels;
    uint32_t samples;
    uint32_t pitch;
    uint8_t block_height;
    uint8_t block_depth;
    uint8_t tile_width;
};

struct level {
    uint64_t offset;
    uint64_t size;
    uint32_t width;
    uint32_t height;
    uint32_t depth;
    uint32_t columns;
    uint32_t rows;
    uint32_t gobs;
    uint32_t block_height;
    uint32_t block_depth;
};

struct image image_flat(
    struct format format, uint32_t width, uint32_t height, uint32_t block);
void image_sample(struct image *image, uint32_t mode);
struct level image_level(const struct image *image, uint32_t index);
void image_measure(struct image *image);
bool image_locate(struct image *image, uint64_t address, uint32_t layer);
bool image_place(const struct image *whole, const struct image *part,
    uint32_t *level, uint32_t *layer);
MTLTextureType image_type(const struct image *image);
