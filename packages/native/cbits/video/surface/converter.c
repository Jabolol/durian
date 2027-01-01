#include <assert.h>

#include "video/video.h"

#define METHOD_INPUT  0x100
#define METHOD_CONFIG 0x1c2
#define METHOD_OUTPUT 0x1c8

#define CONFIG_BYTES  0x610
#define OUTPUT_LAYOUT 8
#define FIRST_SLOT    36
#define SLOT_WORDS    44
#define SLOT_LAYOUT   16

#define FORMAT_NV12 68
#define KIND_PITCH  0
#define KIND_TILED  1

#define PITCH_ALIGNMENT 256u

struct surface {
    uint32_t format : 7;
    uint32_t : 4;
    uint32_t kind : 4;
    uint32_t block_height : 4;
    uint32_t : 13;
    uint32_t reserved;
    uint32_t last_column : 14;
    uint32_t last_row : 14;
    uint32_t : 4;
};

static void convert(uint32_t output, uint32_t input, struct plane plane)
{
    uint64_t bytes = (uint64_t) plane.pitch * plane.rows;
    uint8_t *linear = video_pointer(output, bytes);
    uint8_t *tiled = video_pointer(input, tile_bytes(&plane));
    assert(linear && tiled && "a video surface is not mapped");
    tile_read(&plane, tiled, linear);
    video_touch(linear, bytes);
}

void converter_execute(const uint32_t *registers)
{
    const uint32_t *config =
        video_pointer(registers[METHOD_CONFIG], CONFIG_BYTES);
    assert(config && "the converter setup is not mapped");
    const uint32_t *slot = config + FIRST_SLOT;
    if (!(slot[0] & 1)) {
        return;
    }

    const struct surface *source = (const void *) (slot + SLOT_LAYOUT);
    const struct surface *target = (const void *) (config + OUTPUT_LAYOUT);
    assert(source->format == FORMAT_NV12 && target->format == FORMAT_NV12
        && "unsupported video surface format");
    assert(source->kind == KIND_TILED && target->kind == KIND_PITCH
        && "unsupported video surface layout");
    assert(source->last_column == target->last_column
        && source->last_row == target->last_row
        && "video scaling is not supported");
    assert(!(slot[SLOT_WORDS] & 1) && "video blending is not supported");

    struct plane plane = {
        .line = target->last_column + 1,
        .rows = target->last_row + 1,
        .pitch = (target->last_column + PITCH_ALIGNMENT) & -PITCH_ALIGNMENT,
        .block_height = source->block_height,
    };
    const uint32_t *input = registers + METHOD_INPUT;
    const uint32_t *output = registers + METHOD_OUTPUT;
    convert(output[0], input[0], plane);
    plane.rows = (plane.rows + 1) / 2;
    convert(output[1], input[1], plane);
}
