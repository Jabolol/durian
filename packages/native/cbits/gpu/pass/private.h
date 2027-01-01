#pragma once

#include "gpu/command/maxwell.h"
#import "gpu/pass/pass.h"
#import "gpu/stream/packet.h"
#import "gpu/texture/texture.h"

#define CLEAR_COUNT 32

struct clear {
    struct {
        _Alignas(16) uint32_t color[4];
        float depth;
        uint32_t layer;
    } parameters;
    MTLScissorRect area;
    uint32_t index;
    uint32_t mask;
    bool full;
};

extern struct rendering {
    struct clear clears[CLEAR_COUNT];
    uint32_t clear_count;
    bool open;
    bool disturbed;
} rendering;

bool target_color(
    const uint32_t *registers, uint32_t index, struct image *image);
bool target_depth(const uint32_t *registers, struct image *image);

uint64_t clear_upload(const struct clear *clears, uint32_t count);
void clear_draw(const struct clear *clear, uint64_t address);
