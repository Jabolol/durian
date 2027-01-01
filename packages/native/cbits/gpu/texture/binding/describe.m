#include "gpu/gpu.h"
#import "gpu/texture/binding/header.h"

#define TEXEL_LIMIT (1u << 28)
#define TYPE_FLAT   7

enum header_version {
    HEADER_BUFFER,
    HEADER_PITCH_KEYED,
    HEADER_PITCH,
};

static const struct {
    uint8_t dimension;
    bool layered;
} kinds[16] = {
    {DIMENSION_LINE, false},
    {DIMENSION_PLANE, false},
    {DIMENSION_VOLUME, false},
    {DIMENSION_CUBE, false},
    {DIMENSION_LINE, true},
    {DIMENSION_PLANE, true},
    {DIMENSION_TEXELS, false},
    {DIMENSION_PLANE, false},
    {DIMENSION_CUBE, true},
};

static void describe_extent(struct header *header, uint32_t type)
{
    const uint32_t *words = header->words.at;
    struct image *image = &header->image;
    uint32_t depth = bits(words[5], 16, 14) + 1;
    image->width = bits(words[4], 0, 16) + 1;
    if (header->dimension != DIMENSION_LINE) {
        image->height = bits(words[5], 0, 16) + 1;
    }
    if (header->dimension == DIMENSION_VOLUME) {
        image->depth = depth;
    }
    header->view_layers = (header->layered ? depth : 1)
        * (header->dimension == DIMENSION_CUBE ? 6 : 1);
    header->first_layer = bits(words[2], 16, 5) << 3 | bits(words[4], 16, 3)
        | bits(words[2], 29, 3) << 8;
    image->layers = header->first_layer + header->view_layers;
    if (type != TYPE_FLAT) {
        uint32_t largest =
            larger(larger(image->width, image->height), image->depth);
        image->levels = smaller(
            bits(words[3], 28, 4) + 1, 32 - (uint32_t) __builtin_clz(largest));
    }
}

static void describe_layout(struct header *header, uint32_t version)
{
    const uint32_t *words = header->words.at;
    struct image *image = &header->image;
    if (version == HEADER_PITCH || version == HEADER_PITCH_KEYED) {
        image->pitch = bits(words[3], 0, 16) << 5;
        image->levels = 1;
    } else {
        image->block_height = (uint8_t) bits(words[3], 3, 3);
        image->block_depth = (uint8_t) bits(words[3], 6, 3);
        image->tile_width = (uint8_t) bits(words[3], 10, 3);
    }

    uint32_t last = smaller(bits(words[7], 4, 4), image->levels - 1);
    header->first_level = smaller(bits(words[7], 0, 4), image->levels - 1);
    header->view_levels =
        larger(last, header->first_level) + 1 - header->first_level;
}

void header_describe(struct header *header)
{
    const uint32_t *words = header->words.at;
    struct image *image = &header->image;
    uint32_t version = bits(words[2], 21, 3);
    uint32_t type = bits(words[4], 23, 4);
    *image = image_flat(format_texture(words), 1, 1, 0);
    header->valid = image->format.pixel
        && address_offset(join(words[2] & 0xff, words[1]), &image->offset);
    header->buffer = version == HEADER_BUFFER;
    header->dimension = kinds[type].dimension;
    header->layered = kinds[type].layered;
    if (header->buffer) {
        uint32_t last = bits(words[3], 0, 16) << 16 | bits(words[4], 0, 16);
        image->width = smaller(last + 1, TEXEL_LIMIT);
        header->dimension = DIMENSION_TEXELS;
        return;
    }

    describe_extent(header, type);
    describe_layout(header, version);
    image_sample(image, bits(words[7], 8, 4));
    if (image->samples > 1) {
        header->dimension = DIMENSION_SAMPLES;
    }
    header->valid = header->valid && image->width && image->height;
    if (header->valid) {
        image_measure(image);
    }
}
