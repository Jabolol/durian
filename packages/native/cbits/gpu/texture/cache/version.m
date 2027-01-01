#include "durian/kernel/memory.h"
#import "gpu/texture/cache/cache.h"

#define TRACK_BYTES 0x4000ull

static struct part versions(const struct texture *texture, uint32_t level)
{
    struct part part = texture->parts[level];
    part.inner = 0;
    part.outer = 0;
    for (uint32_t i = 0; i < piece_count(texture); i++) {
        struct range piece = piece_at(texture, level, i);
        uint64_t first = align_up(piece.start, TRACK_BYTES);
        uint64_t last = piece.end / TRACK_BYTES * TRACK_BYTES;
        part.outer +=
            durian_memory_version(piece.start, piece.end - piece.start);
        if (last > first) {
            part.inner += durian_memory_version(first, last - first);
        }
    }

    return part;
}

void texture_watch(struct texture *texture, uint32_t level)
{
    texture->parts[level] = versions(texture, level);
    for (uint32_t i = 0; i < piece_count(texture); i++) {
        struct range piece = piece_at(texture, level, i);
        durian_memory_watch(piece.start, piece.end - piece.start);
    }
}

void texture_check_level(struct texture *texture, uint32_t level)
{
    uint32_t bit = 1u << level;
    const struct part *old = &texture->parts[level];
    struct part now = versions(texture, level);
    bool kept = texture->dirty & bit && !(texture->stale & bit);
    if (now.inner != old->inner || (!kept && now.outer != old->outer)) {
        texture->dirty &= ~bit;
        texture->stale |= bit;
    }
}

void texture_check(struct texture *texture)
{
    const struct image *image = &texture->image;
    if (texture->checked == metal.epoch) {
        return;
    }

    texture->checked = metal.epoch;
    uint64_t version = durian_memory_version(image->offset, image->size);
    if (version != texture->version) {
        texture->version = version;
        for (uint32_t i = 0; i < image->levels; i++) {
            texture_check_level(texture, i);
        }
    }
}
