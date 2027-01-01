#include "gpu/texture/image.h"

#include "gpu/gpu.h"

#define GOB_BYTES    512
#define GOB_LINE     64
#define GOB_LINES    8
#define SAMPLE_LIMIT 4

struct image image_flat(
    struct format format, uint32_t width, uint32_t height, uint32_t block)
{
    return (struct image) {
        .format = format,
        .width = width,
        .height = height,
        .depth = 1,
        .layers = 1,
        .levels = 1,
        .samples = 1,
        .block_height = (uint8_t) bits(block, 4, 4),
        .block_depth = (uint8_t) bits(block, 8, 4),
    };
}

void image_sample(struct image *image, uint32_t mode)
{
    static const uint8_t across[16] = {0, 1, 1, 2, 2, 1, 2, 0, 1, 1, 2, 2};
    static const uint8_t down[16] = {0, 0, 1, 1, 1, 0, 2, 0, 1, 1, 1, 1};
    image->width >>= across[mode & 15];
    image->height >>= down[mode & 15];
    image->samples =
        smaller(1u << (across[mode & 15] + down[mode & 15]), SAMPLE_LIMIT);
}

static uint32_t pieces(uint32_t size, uint32_t piece)
{
    return (uint32_t) (align_up(size, piece) / piece);
}

static uint32_t shrink(uint32_t block, uint32_t gobs)
{
    while (block && gobs <= 1u << (block - 1)) {
        block--;
    }

    return block;
}

static struct level describe(
    const struct image *image, uint32_t index, uint64_t offset)
{
    struct level level = {
        .offset = offset,
        .width = larger(image->width >> index, 1),
        .height = larger(image->height >> index, 1),
        .depth = larger(image->depth >> index, 1),
    };
    level.columns = pieces(level.width, image->format.texel.width);
    level.rows = pieces(level.height, image->format.texel.height);
    uint32_t line = level.columns * image->format.texel.bytes;
    if (image->pitch) {
        level.size = (uint64_t) image->pitch * (level.rows - 1) + line;
        return level;
    }

    uint32_t rows = pieces(level.rows, GOB_LINES);
    level.gobs =
        (uint32_t) align_up(pieces(line, GOB_LINE), 1ull << image->tile_width);
    level.block_height = shrink(image->block_height, rows);
    level.block_depth = shrink(image->block_depth, level.depth);
    level.size = GOB_BYTES * level.gobs
        * align_up(rows, 1ull << level.block_height)
        * align_up(level.depth, 1ull << level.block_depth);
    return level;
}

struct level image_level(const struct image *image, uint32_t index)
{
    struct level level = describe(image, 0, 0);
    for (uint32_t i = 1; i <= index; i++) {
        level = describe(image, i, level.offset + level.size);
    }

    return level;
}

void image_measure(struct image *image)
{
    struct level last = image_level(image, image->levels - 1);
    uint64_t used = last.offset + last.size;
    if (!image->layer_stride) {
        struct level first = image_level(image, 0);
        uint64_t block = (uint64_t) GOB_BYTES
            << (first.block_height + first.block_depth);
        image->layer_stride = image->pitch ? used : align_up(used, block);
    }
    image->size = image->layer_stride * (image->layers - 1) + used;
}

bool image_locate(struct image *image, uint64_t address, uint32_t layer)
{
    if (!image->format.pixel || !image->width || !image->height) {
        return false;
    }
    if (!address_offset(address, &image->offset)) {
        gpu_report("the surface at %#llx is not mapped", address);
        return false;
    }

    image_measure(image);
    image->offset += layer * image->layer_stride;
    return true;
}

static bool same_texels(const struct format *whole, const struct format *part)
{
    if (whole->texel.bytes != part->texel.bytes
        || whole->texel.width != part->texel.width
        || whole->texel.height != part->texel.height) {
        return false;
    }
    if (whole->texel.width > 1) {
        return whole->pixel == part->pixel || whole->srgb == part->pixel
            || whole->pixel == part->srgb;
    }

    return whole->packing == part->packing
        || (whole->packing == DEPTH_DIRECT && part->kind == COMPONENT_FLOAT
            && part->texel.components == 1);
}

bool image_place(const struct image *whole, const struct image *part,
    uint32_t *level, uint32_t *layer)
{
    if (part->offset < whole->offset || whole->samples != part->samples
        || (whole->depth > 1) != (part->depth > 1)
        || whole->pitch != part->pitch || part->levels > whole->levels
        || !same_texels(&whole->format, &part->format)) {
        return false;
    }

    uint64_t inside = (part->offset - whole->offset) % whole->layer_stride;
    uint64_t index = (part->offset - whole->offset) / whole->layer_stride;
    if (index + part->layers > whole->layers
        || (part->layers > 1 && part->layer_stride != whole->layer_stride)) {
        return false;
    }

    struct level wanted = describe(part, 0, inside);
    struct level found = describe(whole, 0, 0);
    *layer = (uint32_t) index;
    *level = 0;
    while (found.offset < inside && *level + part->levels < whole->levels) {
        found = describe(whole, ++*level, found.offset + found.size);
    }

    return !memcmp(&found, &wanted, sizeof(found));
}

MTLTextureType image_type(const struct image *image)
{
    if (image->depth > 1) {
        return MTLTextureType3D;
    }
    if (image->samples > 1) {
        return image->layers > 1 ? MTLTextureType2DMultisampleArray
                                 : MTLTextureType2DMultisample;
    }

    return image->layers > 1 ? MTLTextureType2DArray : MTLTextureType2D;
}
