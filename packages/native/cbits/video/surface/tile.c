#include <arm_neon.h>

#include "video/video.h"

#define GOB_BYTES 512
#define GOB_LINE  64
#define GOB_ROWS  8
#define GOB_HALF  256
#define PAIR_LINE 32

typedef void copy_pair(uint8_t *tiled, uint8_t *linear, uint32_t pitch);

static uint32_t divide_up(uint32_t value, uint32_t step)
{
    return (value + step - 1) / step;
}

uint64_t tile_bytes(const struct plane *plane)
{
    uint32_t blocks = divide_up(plane->rows, GOB_ROWS << plane->block_height);
    uint64_t gobs = divide_up(plane->line, GOB_LINE);
    return (gobs * blocks * GOB_BYTES) << plane->block_height;
}

static uint64_t gob_offset(
    const struct plane *plane, uint32_t column, uint32_t row)
{
    uint64_t gobs = divide_up(plane->line, GOB_LINE);
    uint64_t block = (row >> plane->block_height) * gobs + column;
    uint64_t inside = row & ((1u << plane->block_height) - 1);
    return ((block << plane->block_height) + inside) * GOB_BYTES;
}

static void write_pair(uint8_t *tiled, uint8_t *linear, uint32_t pitch)
{
    uint8x16x4_t a = vld1q_u8_x4(linear);
    uint8x16x4_t b = vld1q_u8_x4(linear + pitch);
    uint8x16x4_t left = {{a.val[0], b.val[0], a.val[1], b.val[1]}};
    uint8x16x4_t right = {{a.val[2], b.val[2], a.val[3], b.val[3]}};
    vst1q_u8_x4(tiled, left);
    vst1q_u8_x4(tiled + GOB_HALF, right);
}

static void read_pair(uint8_t *tiled, uint8_t *linear, uint32_t pitch)
{
    uint8x16x4_t left = vld1q_u8_x4(tiled);
    uint8x16x4_t right = vld1q_u8_x4(tiled + GOB_HALF);
    uint8x16x4_t a = {{left.val[0], left.val[2], right.val[0], right.val[2]}};
    uint8x16x4_t b = {{left.val[1], left.val[3], right.val[1], right.val[3]}};
    vst1q_u8_x4(linear, a);
    vst1q_u8_x4(linear + pitch, b);
}

static inline __attribute__((always_inline)) void copy(
    const struct plane *plane, uint8_t *tiled, uint8_t *linear,
    copy_pair *copy_rows)
{
    for (uint32_t top = 0; top < plane->rows; top += GOB_ROWS) {
        uint8_t *line = linear + top * plane->pitch;
        uint32_t left = plane->rows - top;
        uint32_t rows = left < GOB_ROWS ? left : GOB_ROWS;
        for (uint32_t x = 0; x < plane->line; x += GOB_LINE) {
            uint8_t *gob =
                tiled + gob_offset(plane, x / GOB_LINE, top / GOB_ROWS);
            for (uint32_t y = 0; y < rows; y += 2) {
                copy_rows(gob + y * PAIR_LINE, line + x + y * plane->pitch,
                    plane->pitch);
            }
        }
    }
}

void tile_write(const struct plane *plane, uint8_t *tiled, uint8_t *linear)
{
    copy(plane, tiled, linear, write_pair);
}

void tile_read(const struct plane *plane, uint8_t *tiled, uint8_t *linear)
{
    copy(plane, tiled, linear, read_pair);
}
