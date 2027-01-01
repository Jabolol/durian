#pragma once

#import "gpu/texture/texture.h"

struct range {
    uint64_t start;
    uint64_t end;
};

struct found {
    struct texture **textures;
    uint32_t count;
};

void buckets_link(struct texture *texture);
void buckets_unlink(const struct texture *texture);
struct found buckets_collect(struct range range);
void buckets_forget(struct found found);

struct texture *texture_create(
    const struct image *image, MTLTextureUsage usage);
void texture_retire(struct texture *texture);
bool texture_idle(const struct texture *texture);
void views_drop(struct texture *texture);

void texture_watch(struct texture *texture, uint32_t level);
void texture_check(struct texture *texture);
void texture_check_level(struct texture *texture, uint32_t level);
void texture_save(struct texture *texture);

static inline struct range range_at(uint64_t offset, uint64_t size)
{
    return (struct range) {offset, offset + size};
}

static inline struct range image_range(const struct image *image)
{
    return range_at(image->offset, image->size);
}

static inline uint32_t lowest(uint32_t mask)
{
    return (uint32_t) __builtin_ctz(mask);
}

static inline uint32_t piece_count(const struct texture *texture)
{
    return texture->image.levels > 1 ? texture->image.layers : 1;
}

static inline struct range piece_at(
    const struct texture *texture, uint32_t level, uint32_t index)
{
    const struct image *image = &texture->image;
    if (image->levels == 1) {
        return image_range(image);
    }

    const struct level *part = &texture->parts[level].level;
    return range_at(image->offset + part->offset + index * image->layer_stride,
        part->size);
}
