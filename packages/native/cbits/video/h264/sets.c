#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

#include "video/h264/h264.h"

#define SEQUENCE_HIGH_5_1 0x67640033
#define PICTURE_UNIT      0x68
#define FIRST_SCALE       8

static_assert(offsetof(struct h264_picture, stream_bytes) == 0x48, "");
static_assert(offsetof(struct h264_picture, decoded) == 0xc0, "");
static_assert(offsetof(struct h264_picture, scaling_4x4) == 0x1c0, "");
static_assert(sizeof(struct h264_picture) == 0x2d4, "");

struct writer {
    uint8_t raw[H264_SET_BYTES];
    uint32_t count;
};

static void bits_put(struct writer *writer, uint32_t value, uint32_t count)
{
    while (count--) {
        uint32_t bit = (value >> count & 1) << (7 - writer->count % 8);
        writer->raw[writer->count++ / 8] |= (uint8_t) bit;
    }
}

static void bits_put_flag(struct writer *writer, uint32_t value)
{
    bits_put(writer, value != 0, 1);
}

static void bits_put_unsigned(struct writer *writer, uint32_t value)
{
    uint32_t length = 32 - (uint32_t) __builtin_clz(value + 1);
    bits_put(writer, 0, length - 1);
    bits_put(writer, value + 1, length);
}

static void bits_put_signed(struct writer *writer, int32_t value)
{
    bits_put_unsigned(
        writer, value > 0 ? 2 * (uint32_t) value - 1 : 2 * (uint32_t) -value);
}

static uint32_t bits_finish(struct writer *writer, uint8_t *bytes)
{
    bits_put(writer, 1, 1);
    uint32_t count = 0;
    uint32_t zeros = 0;
    for (uint32_t i = 0; 8 * i < writer->count; i++) {
        uint8_t byte = writer->raw[i];
        if (zeros == 2 && byte <= 3) {
            bytes[count++] = 3;
            zeros = 0;
        }
        assert(count + 1 < H264_SET_BYTES && "parameter set too large");
        bytes[count++] = byte;
        zeros = byte ? 0 : zeros + 1;
    }
    return count;
}

static uint32_t take_unsigned(uint64_t *bits)
{
    uint32_t zeros = (uint32_t) __builtin_clzll(*bits | 1) % 32;
    uint32_t value = (uint32_t) (*bits << zeros >> (63 - zeros)) - 1;
    *bits <<= 2 * zeros + 1;
    return value;
}

uint32_t h264_picture_set(const uint8_t *slice)
{
    uint64_t bits;
    memcpy(&bits, slice + 1, sizeof(bits));
    bits = __builtin_bswap64(bits);
    take_unsigned(&bits);
    take_unsigned(&bits);
    return take_unsigned(&bits);
}

static void next_position(uint32_t size, uint32_t *x, uint32_t *y)
{
    bool up = (*x + *y) % 2 == 0;
    uint32_t *ahead = up ? x : y;
    uint32_t *behind = up ? y : x;
    if (*ahead == size - 1) {
        ++*behind;
        return;
    }

    ++*ahead;
    *behind -= *behind != 0;
}

static void put_scales(
    struct writer *writer, const uint8_t *scales, uint32_t size)
{
    bits_put_flag(writer, 1);
    uint8_t last = FIRST_SCALE;
    uint32_t x = 0;
    uint32_t y = 0;
    for (uint32_t i = 0; i < size * size; i++) {
        uint8_t scale = scales[y * size + x];
        bits_put_signed(writer, (int8_t) (scale - last));
        last = scale;
        next_position(size, &x, &y);
    }
}

static void put_transform(
    struct writer *writer, const struct h264_picture *picture)
{
    bits_put_flag(writer, picture->transform_8x8);
    bits_put_flag(writer, 1);
    for (uint32_t i = 0; i < 6; i++) {
        put_scales(writer, picture->scaling_4x4[i], 4);
    }
    for (uint32_t i = 0; i < 2 && picture->transform_8x8; i++) {
        put_scales(writer, picture->scaling_8x8[i], 8);
    }
    bits_put_signed(writer, picture->second_chroma_quantizer);
}

static uint32_t write_sequence(uint8_t *bytes,
    const struct h264_picture *picture, uint32_t reference_count)
{
    struct writer writer = {0};
    bits_put(&writer, SEQUENCE_HIGH_5_1, 32);
    bits_put_unsigned(&writer, 0);
    bits_put_unsigned(&writer, picture->chroma_format);
    bits_put_unsigned(&writer, 0);
    bits_put_unsigned(&writer, 0);
    bits_put_flag(&writer, picture->lossless);
    bits_put_flag(&writer, 0);
    bits_put_unsigned(&writer, picture->log2_max_frame_minus4);
    bits_put_unsigned(&writer, picture->order_type);
    if (picture->order_type == 0) {
        bits_put_unsigned(&writer, picture->log2_max_order_minus4);
    }
    bits_put_unsigned(&writer, reference_count);
    bits_put_flag(&writer, 0);
    bits_put_unsigned(&writer, picture->width - 1);
    bits_put_unsigned(&writer, picture->height - 1);
    bits_put_flag(&writer, 1);
    bits_put_flag(&writer, picture->direct_8x8);
    bits_put(&writer, 0, 2);
    return bits_finish(&writer, bytes);
}

static uint32_t write_picture(
    uint8_t *bytes, const struct h264_picture *picture, uint32_t picture_set)
{
    struct writer writer = {0};
    bits_put(&writer, PICTURE_UNIT, 8);
    bits_put_unsigned(&writer, picture_set);
    bits_put_unsigned(&writer, 0);
    bits_put_flag(&writer, picture->entropy_coding);
    bits_put_flag(&writer, picture->order_present);
    bits_put_unsigned(&writer, 0);
    bits_put_unsigned(&writer, picture->references[0]);
    bits_put_unsigned(&writer, picture->references[1]);
    bits_put_flag(&writer, picture->weighted);
    bits_put(&writer, picture->weighted_pairs, 2);
    bits_put_signed(&writer, picture->quantizer_minus26);
    bits_put_signed(&writer, 0);
    bits_put_signed(&writer, picture->chroma_quantizer);
    bits_put_flag(&writer, picture->deblocking_control);
    bits_put_flag(&writer, picture->constrained_intra);
    bits_put_flag(&writer, picture->redundant_count);
    put_transform(&writer, picture);
    return bits_finish(&writer, bytes);
}

void h264_write_sets(struct h264_sets *sets,
    const struct h264_picture *picture, uint32_t reference_count,
    uint32_t picture_set)
{
    assert(picture->frames_only && "interlaced video is not supported");
    assert(picture->order_type != 1 && "unsupported picture order type");
    sets->sequence_bytes =
        write_sequence(sets->sequence, picture, reference_count);
    sets->picture_bytes = write_picture(sets->picture, picture, picture_set);
}
