#pragma once

#import "gpu/shader/program.h"

struct half {
    struct translation translation;
    uint64_t hash;
    uint32_t size;
    _Atomic bool ready;
    __strong id<MTLRenderPipelineState> state;
};

extern const struct durian_shader_environment half_environment;

struct half *half_take(const struct program *program);
MTL4RenderPipelineDescriptor *half_descriptor(
    MTL4FunctionDescriptor *vertex, MTL4FunctionDescriptor *pixel);
