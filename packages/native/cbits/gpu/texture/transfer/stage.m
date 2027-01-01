#import "gpu/texture/transfer/transfer.h"

#define UPLOAD_ROOM       0x10000ull
#define STAGING_ALIGNMENT 256ull

static struct plane carve(struct block *room, uint32_t line, uint64_t rows)
{
    struct plane plane = {*room, line};
    uint64_t size = align_up(line * rows, STAGING_ALIGNMENT);
    room->address += size;
    room->offset += size;
    return plane;
}

static uint64_t lay_out(const struct texture *texture, uint32_t mask,
    struct block room, struct staged *staged)
{
    const struct image *image = &texture->image;
    uint64_t start = room.offset;
    for (uint32_t rest = mask; rest; rest &= rest - 1) {
        const struct level *level = &texture->parts[lowest(rest)].level;
        struct staged *planes = &staged[lowest(rest)];
        uint64_t rows = (uint64_t) level->rows * level->depth * image->layers;
        uint64_t line =
            align_up(level->columns * image->format.texel.bytes, 16);
        planes->packed = carve(&room, (uint32_t) line, rows);
        if (is_converted(image)) {
            planes->depth = carve(&room, level->columns * 4, rows);
            planes->stencil = carve(&room, level->columns, rows);
        }
    }

    return room.offset - start;
}

void texture_stage(
    const struct texture *texture, uint32_t mask, struct staged *staged)
{
    const struct image *image = &texture->image;
    if (is_linear(image)) {
        staged[0].packed = (struct plane) {
            .block.buffer = metal.ram,
            .block.offset = image->offset - metal.ram_offset,
            .line = image->pitch,
        };
        return;
    }

    uint64_t size = lay_out(texture, mask, (struct block) {0}, staged);
    metal_reserve_upload(UPLOAD_ROOM);
    lay_out(texture, mask, metal_staging(size), staged);
}
