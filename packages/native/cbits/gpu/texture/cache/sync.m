#import "gpu/texture/cache/cache.h"
#import "gpu/texture/transfer/transfer.h"

static uint64_t last_order;

static bool touches(
    const struct texture *texture, uint32_t level, struct range range)
{
    for (uint32_t i = 0; i < piece_count(texture); i++) {
        struct range piece = piece_at(texture, level, i);
        if (piece.start < range.end && range.start < piece.end) {
            return true;
        }
    }

    return false;
}

static void save_beneath(
    const struct texture *texture, uint32_t level, uint64_t order);

static void save_level(struct texture *texture, uint32_t level)
{
    uint32_t bit = 1u << level;
    texture_check_level(texture, level);
    if (!(texture->dirty & bit)) {
        return;
    }

    const struct image *image = &texture->image;
    const struct part *part = &texture->parts[level];
    save_beneath(texture, level, part->order);
    if (image->samples == 1) {
        texture_store(texture, level);
        metal_ram_written(image->offset + part->level.offset,
            image->layer_stride * (image->layers - 1) + part->level.size);
    }
    texture->dirty &= ~bit;
    texture_check_level(texture, level);
}

static void save_range(struct range range, uint64_t order)
{
    struct found found = buckets_collect(range);
    for (uint32_t i = 0; i < found.count; i++) {
        struct texture *texture = found.textures[i];
        for (uint32_t rest = texture->dirty; rest; rest &= rest - 1) {
            uint32_t level = lowest(rest);
            if (texture->parts[level].order < order
                && touches(texture, level, range)) {
                save_level(texture, level);
            }
        }
    }
    buckets_forget(found);
}

static void save_beneath(
    const struct texture *texture, uint32_t level, uint64_t order)
{
    for (uint32_t i = 0; i < piece_count(texture); i++) {
        save_range(piece_at(texture, level, i), order);
    }
}

void texture_save(struct texture *texture)
{
    for (uint32_t rest = texture->dirty; rest; rest &= rest - 1) {
        save_level(texture, lowest(rest));
    }
}

void textures_flush(uint64_t offset, uint64_t size)
{
    save_range(range_at(offset, size), UINT64_MAX);
}

static void outdate(struct range range, const struct texture *writer)
{
    struct found found = buckets_collect(range);
    for (uint32_t i = 0; i < found.count; i++) {
        struct texture *texture = found.textures[i];
        uint32_t levels = texture == writer ? 0 : texture->image.levels;
        uint32_t last = piece_count(texture) - 1;
        for (uint32_t j = 0; j < levels; j++) {
            if (!touches(texture, j, range)) {
                continue;
            }

            texture->stale |= 1u << j;
            if (!writer
                || (piece_at(texture, j, 0).start >= range.start
                    && piece_at(texture, j, last).end <= range.end)) {
                texture->dirty &= ~(1u << j);
            }
        }
    }
    buckets_forget(found);
}

void textures_invalidate(uint64_t offset, uint64_t size)
{
    outdate(range_at(offset, size), NULL);
}

void texture_written(struct texture *texture, uint32_t level)
{
    if (texture->dirty >> level & 1) {
        return;
    }

    texture->dirty |= 1u << level;
    texture_watch(texture, level);
    texture->parts[level].order = ++last_order;
    for (uint32_t i = 0; i < piece_count(texture); i++) {
        outdate(piece_at(texture, level, i), texture);
    }
}

void texture_refresh(
    struct texture *texture, uint32_t first, uint32_t count, bool overwritten)
{
    const struct image *image = &texture->image;
    texture->used = metal.frames;
    texture_check(texture);
    uint32_t mask = ((1u << count) - 1) << first & texture->stale;
    for (uint32_t rest = mask; rest; rest &= rest - 1) {
        uint32_t level = lowest(rest);
        if (!overwritten) {
            save_beneath(texture, level, UINT64_MAX);
        }
        texture_watch(texture, level);
    }
    texture->dirty &= ~mask;
    texture->stale &= ~mask;
    if (mask && !overwritten && image->samples == 1) {
        bool early = !(mask & ~texture->fresh)
            && !metal_is_writing(image->offset, image->size);
        texture_load(texture, mask, early);
    }
    texture->fresh &= ~mask;
}
