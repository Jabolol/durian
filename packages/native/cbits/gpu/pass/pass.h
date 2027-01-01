#pragma once

#include "gpu/draw/state.h"
#import "gpu/metal/metal.h"

#define DEPTH_TARGET     TARGET_COUNT
#define STENCIL_TARGET   (TARGET_COUNT + 1)
#define ATTACHMENT_COUNT (TARGET_COUNT + 2)

struct shape {
    uint16_t colors[TARGET_COUNT];
    uint8_t kinds[TARGET_COUNT];
    bool depth;
    bool stencil;
    uint16_t samples;
    uint32_t width;
    uint32_t height;
};

struct attachment {
    struct texture *texture;
    __strong id<MTLTexture> view;
    uint32_t level;
    uint32_t layers;
};

struct pass {
    struct attachment targets[ATTACHMENT_COUNT];
    struct shape shape;
    uint8_t twins[TARGET_COUNT];
    bool has_twins;
};

extern struct pass pass;

void pass_prepare(const uint32_t *registers);
MTLScissorRect pass_area(const uint32_t *registers, bool scissored);
bool pass_open(void);
void pass_follow(void);
void pass_count(bool counting);
