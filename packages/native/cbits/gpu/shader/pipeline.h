#pragma once

#include <stdatomic.h>

#import "gpu/pass/pass.h"
#import "gpu/shader/program.h"

#define FIRST_VERTEX_BUFFER 30
#define EMPTY_VERTEX_BUFFER (FIRST_VERTEX_BUFFER - VERTEX_BUFFER_COUNT)

struct pipeline_key {
    uint32_t module;
    uint32_t samples;
    uint32_t colors[TARGET_COUNT];
    uint32_t blends[TARGET_COUNT];
    uint32_t attributes[ATTRIBUTE_COUNT];
    uint32_t divisors[VERTEX_BUFFER_COUNT];
    uint32_t instanced;
    uint32_t enabled;
    uint32_t still;
    uint32_t coverage;
};

struct pipeline {
    uint64_t hash;
    struct pipeline_key key;
    uint32_t constants[ROLE_COUNT];
    __strong id<MTLRenderPipelineState> state;
    __strong NSOperation *creation;
    _Atomic bool created;
};

struct pipeline *pipeline_find(const uint32_t *registers,
    struct module *module, const struct shape *shape);
bool pipeline_created(const struct pipeline *pipeline);
id<MTLRenderPipelineState> pipeline_state(const struct pipeline *pipeline);

uint32_t blend_pack(const uint32_t *registers, uint32_t index);
void blend_apply(MTL4RenderPipelineColorAttachmentDescriptor *color,
    MTLPixelFormat pixel, uint32_t blend);
void vertex_describe(
    struct pipeline_key *key, const uint32_t *registers, uint32_t used);
MTLVertexDescriptor *vertex_layout(const struct pipeline_key *key);
