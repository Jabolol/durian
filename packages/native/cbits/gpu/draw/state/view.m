#include <math.h>

#import "gpu/draw/draw.h"

#define BEYOND_FAR       (1 + 0x1p-20f)
#define ORIGIN_LOWER     0x01
#define CULL_FRONT       0x404
#define FRONT_CLOCKWISE  0x900
#define MODE_LINE        0x1b01
#define ORIGIN_FLIP      0x10
#define SWIZZLE_NEGATE_Y 3

struct support {
    float viewport[2];
    float far;
    float unused;
    float transform[4];
    float direction;
    float point_size;
    float alpha_reference;
    uint32_t zeros[9];
};

static struct {
    MTLViewport viewport;
    struct support support;
    uint64_t address;
    bool changed;
} view;

static MTLViewport viewport_of(const uint32_t *registers)
{
    const uint32_t *shape = registers + THREED_VIEWPORT_SCALE;
    float width = fabsf(real(shape[0]));
    float height = fabsf(real(shape[1]));
    float depth = real(shape[2]);
    float middle = real(shape[5]);
    bool symmetric = !(registers[THREED_DEPTH_MODE] & 1);
    return (MTLViewport) {
        .originX = real(shape[3]) - width,
        .originY = real(shape[4]) - height,
        .width = 2 * width,
        .height = 2 * height,
        .znear = fminf(fmaxf(middle - (symmetric ? depth : 0), 0), 1),
        .zfar = fminf(fmaxf(middle + depth, 0), 1),
    };
}

static struct support support_of(const uint32_t *registers)
{
    const uint32_t *shape = registers + THREED_VIEWPORT_SCALE;
    bool lower = registers[THREED_WINDOW_ORIGIN] & ORIGIN_LOWER;
    bool negated = bits(shape[6], 4, 3) == SWIZZLE_NEGATE_Y;
    float height = lower != negated ? -real(shape[1]) : real(shape[1]);
    return (struct support) {
        .viewport = {real(shape[0]) < 0 ? -1 : 1, height < 0 ? 1 : -1},
        .far = clamps_depth(registers) ? BEYOND_FAR : 1,
        .transform = {1, lower ? -1 : 1, 0,
            lower ? (float) pass.shape.height : 0},
        .direction = lower ? -1 : 1,
        .point_size = real(registers[THREED_POINT_SIZE]),
        .alpha_reference = real(registers[THREED_ALPHA_REFERENCE]),
    };
}

bool view_update(const uint32_t *registers)
{
    if (is_dirty(GROUP_VIEWPORT | GROUP_ENVIRONMENT | GROUP_RASTER)) {
        view.viewport = viewport_of(registers);
        view.support = support_of(registers);
        view.changed = true;
    }

    return view.viewport.width > 0 && view.viewport.height > 0;
}

uint64_t view_support(void)
{
    if (view.changed || drawing.epoch != metal.epoch) {
        struct block block = metal_upload(sizeof(view.support), 16);
        memcpy(block.bytes, &view.support, sizeof(view.support));
        view.address = block.address;
        view.changed = false;
    }

    return view.address;
}

static void apply_raster(const uint32_t *registers)
{
    bool clockwise = registers[THREED_FRONT_FACE] == FRONT_CLOCKWISE;
    bool flipped = registers[THREED_WINDOW_ORIGIN] & ORIGIN_FLIP;
    bool lines = registers[THREED_POLYGON_MODE_FRONT] == MODE_LINE;
    bool front = registers[THREED_CULL_FACE] == CULL_FRONT;
    struct raster raster = {
        .cull = !(registers[THREED_CULL] & 1) ? MTLCullModeNone
            : front                           ? MTLCullModeFront
                                              : MTLCullModeBack,
        .winding = clockwise != flipped ? MTLWindingClockwise
                                        : MTLWindingCounterClockwise,
        .fill = lines ? MTLTriangleFillModeLines : MTLTriangleFillModeFill,
        .clip = clamps_depth(registers) ? MTLDepthClipModeClamp
                                        : MTLDepthClipModeClip,
    };
    if (registers[THREED_BIAS_FILL] & 1) {
        raster.bias = real(registers[THREED_BIAS_CONSTANT]) / 2;
        raster.slope = real(registers[THREED_BIAS_SLOPE]);
        raster.clamp = real(registers[THREED_BIAS_CLAMP]);
    }

    packet_next(ORDER_RASTER)->raster = raster;
}

void state_apply(const uint32_t *registers)
{
    if (is_dirty(GROUP_PROGRAM)) {
        packet_next(ORDER_PIPELINE)->pipeline = drawing.pipeline;
    }
    if (is_dirty(GROUP_VIEWPORT | GROUP_ENVIRONMENT)) {
        packet_next(ORDER_VIEWPORT)->viewport = view.viewport;
    }
    if (is_dirty(GROUP_SCISSOR)) {
        packet_next(ORDER_SCISSOR)->scissor = pass_area(registers, true);
    }
    depth_apply(registers);
    if (is_dirty(GROUP_RASTER | GROUP_VIEWPORT)) {
        apply_raster(registers);
    }
    if (is_dirty(GROUP_BLEND_COLOR)) {
        memcpy(packet_next(ORDER_BLEND_COLOR)->color,
            registers + THREED_BLEND_CONSTANT, 4 * sizeof(float));
    }
}
