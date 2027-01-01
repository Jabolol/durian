#include <string.h>

#import "gpu/draw/draw.h"
#import "gpu/pass/private.h"

#define CLEAR_DEPTH     1
#define CLEAR_STENCIL   2
#define RESPECT_STENCIL (1u << 0)
#define USE_RECTANGLE   (1u << 4)
#define USE_SCISSOR     (1u << 8)
#define USE_VIEWPORT    (1u << 12)

static MTLScissorRect clip(
    MTLScissorRect area, uint32_t horizontal, uint32_t vertical)
{
    NSUInteger right = MIN(area.x + area.width, horizontal >> 16);
    NSUInteger bottom = MIN(area.y + area.height, vertical >> 16);
    area.x = MIN(MAX(area.x, horizontal & 0xffff), area.x + area.width);
    area.y = MIN(MAX(area.y, vertical & 0xffff), area.y + area.height);
    area.width = right > area.x ? right - area.x : 0;
    area.height = bottom > area.y ? bottom - area.y : 0;
    return area;
}

MTLScissorRect pass_area(const uint32_t *registers, bool scissored)
{
    const uint32_t *scissor = registers + THREED_SCISSOR;
    MTLScissorRect area = {0, 0, pass.shape.width, pass.shape.height};
    return scissored && scissor[0] & 1 ? clip(area, scissor[1], scissor[2])
                                       : area;
}

static MTLScissorRect clear_area(const uint32_t *registers)
{
    uint32_t control = registers[THREED_CLEAR_CONTROL];
    MTLScissorRect area = pass_area(registers, control & USE_SCISSOR);
    if (control & USE_RECTANGLE) {
        area = clip(area, registers[THREED_CLEAR_RECT_X],
            registers[THREED_CLEAR_RECT_Y]);
    }
    if (control & USE_VIEWPORT) {
        uint32_t x = registers[THREED_VIEWPORT_CLIP];
        uint32_t y = registers[THREED_VIEWPORT_CLIP + 1];
        area = clip(area, x + (x << 16), y + (y << 16));
    }

    return area;
}

static void add_clear(const struct clear *clear)
{
    if (clear->parameters.layer >= pass.targets[clear->index].layers) {
        return;
    }
    if (rendering.open) {
        uint64_t address = clear_upload(clear, 1);
        if (rendering.open) {
            clear_draw(clear, address);
            return;
        }
    }
    if (rendering.clear_count == CLEAR_COUNT) {
        pass_end();
    }

    uint32_t kept = 0;
    for (uint32_t i = 0; i < rendering.clear_count; i++) {
        const struct clear *old = &rendering.clears[i];
        if (!clear->full || old->index != clear->index
            || old->parameters.layer != clear->parameters.layer) {
            rendering.clears[kept++] = *old;
        }
    }
    rendering.clears[kept] = *clear;
    rendering.clear_count = kept + 1;
}

static uint32_t metal_mask(uint32_t mask)
{
    return (mask & 1) << 3 | (mask & 2) << 1 | (mask & 4) >> 1 | mask >> 3;
}

static void clear_color(
    const uint32_t *registers, uint32_t value, struct clear clear)
{
    uint32_t mask = bits(value, 2, 4);
    clear.index = bits(value, 6, 4);
    while (clear.index < TARGET_COUNT
        && pass.twins[clear.index] != TARGET_COUNT) {
        clear.index = pass.twins[clear.index];
    }
    if (clear.index >= TARGET_COUNT || !mask) {
        return;
    }

    clear.mask = metal_mask(mask);
    clear.full &= mask == 0xf;
    memcpy(clear.parameters.color, registers + THREED_CLEAR_COLOR,
        sizeof(clear.parameters.color));
    add_clear(&clear);
}

static void clear_depth(const uint32_t *registers, struct clear clear)
{
    clear.index = DEPTH_TARGET;
    clear.parameters.depth = real(registers[THREED_CLEAR_DEPTH]);
    add_clear(&clear);
}

static void clear_stencil(const uint32_t *registers, struct clear clear)
{
    bool masked = registers[THREED_CLEAR_CONTROL] & RESPECT_STENCIL;
    clear.index = STENCIL_TARGET;
    clear.mask = masked ? registers[THREED_STENCIL_WRITE_MASK] & 0xff : 0xff;
    clear.full &= clear.mask == 0xff;
    clear.parameters.color[0] = registers[THREED_CLEAR_STENCIL] & 0xff;
    add_clear(&clear);
}

void clear_run(const uint32_t *registers, uint32_t value)
{
    @autoreleasepool {
        pass_prepare(registers);
        MTLScissorRect area = clear_area(registers);
        if (!area.width || !area.height) {
            return;
        }

        struct clear clear = {
            .full = area.width == pass.shape.width
                && area.height == pass.shape.height,
            .area = area,
            .parameters.layer = bits(value, 10, 16),
        };
        if (value & CLEAR_DEPTH) {
            clear_depth(registers, clear);
        }
        if (value & CLEAR_STENCIL) {
            clear_stencil(registers, clear);
        }
        clear_color(registers, value, clear);
    }
}
