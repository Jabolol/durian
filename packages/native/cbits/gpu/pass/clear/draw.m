#include <assert.h>
#include <string.h>

#include "gpu/cache.h"
#import "gpu/draw/draw.h"
#import "gpu/pass/private.h"

struct key {
    uint16_t colors[TARGET_COUNT];
    uint32_t index;
    uint32_t mask;
    uint32_t samples;
    uint32_t kind;
};

static struct cache pipelines;

static id<MTLRenderPipelineState> create_pipeline(const struct key *key)
{
    static NSString *const names[] = {@"float", @"sint", @"uint"};
    MTL4RenderPipelineDescriptor *descriptor =
        [MTL4RenderPipelineDescriptor new];
    descriptor.vertexFunctionDescriptor =
        metal_function(metal.library, @"clear_corner");
    descriptor.rasterSampleCount = key->samples;
    descriptor.inputPrimitiveTopology = MTLPrimitiveTopologyClassTriangle;
    if (key->index < TARGET_COUNT) {
        descriptor.fragmentFunctionDescriptor = metal_function(metal.library,
            [NSString stringWithFormat:@"clear_%@_%u", names[key->kind],
                key->index]);
    }
    for (uint32_t i = 0; i < TARGET_COUNT; i++) {
        descriptor.colorAttachments[i].pixelFormat = key->colors[i];
        descriptor.colorAttachments[i].writeMask =
            i == key->index ? key->mask : MTLColorWriteMaskNone;
    }

    id<MTLRenderPipelineState> state = metal_pipeline(descriptor, nil);
    assert(state && "failed to create a clear pipeline");
    return state;
}

static id<MTLRenderPipelineState> find_pipeline(const struct clear *clear)
{
    struct key key = {.index = DEPTH_TARGET, .samples = pass.shape.samples};
    memcpy(key.colors, pass.shape.colors, sizeof(key.colors));
    if (clear->index < TARGET_COUNT) {
        key.index = clear->index;
        key.mask = clear->mask;
        key.kind = pass.shape.kinds[clear->index];
    }

    __strong id *state = cache_slot(&pipelines, &key, sizeof(key));
    *state = *state ? *state : create_pipeline(&key);
    return *state;
}

static struct depth_key depth_of(const struct clear *clear)
{
    struct depth_key key = {
        .depth = MTLCompareFunctionAlways
            | (uint32_t) (clear->index == DEPTH_TARGET) << 3
            | (uint32_t) (clear->index == STENCIL_TARGET) << 4,
    };
    if (clear->index == STENCIL_TARGET) {
        key.masks = (clear->mask << 8 | 0xff) * 0x10001;
        key.front[2] = MTLStencilOperationReplace;
        key.front[3] = MTLCompareFunctionAlways;
        memcpy(key.back, key.front, sizeof(key.back));
    }
    return key;
}

uint64_t clear_upload(const struct clear *clears, uint32_t count)
{
    struct block block = metal_upload(count * sizeof(*clears), 16);
    memcpy(block.bytes, clears, count * sizeof(*clears));
    return block.address;
}

void clear_draw(const struct clear *clear, uint64_t address)
{
    struct depth_key depth = depth_of(clear);
    uint32_t reference = clear->parameters.color[0];
    pass_count(false);
    packet_next(ORDER_TABLES)->flag = true;
    stream_address(TABLE_QUAD, 0, address);
    packet_object(ORDER_STATE, find_pipeline(clear));
    packet_object(ORDER_DEPTH, depth_state(&depth));
    packet_next(ORDER_STENCIL)->stencil =
        (struct stencil) {reference, reference};
    packet_next(ORDER_RASTER)->raster =
        (struct raster) {.cull = MTLCullModeNone};
    packet_next(ORDER_VIEWPORT)->viewport =
        (MTLViewport) {0, 0, pass.shape.width, pass.shape.height, 0, 1};
    packet_next(ORDER_SCISSOR)->scissor = clear->area;
    packet_next(ORDER_DRAW)->mesh = (struct mesh) {
        .primitive = MTLPrimitiveTypeTriangle,
        .count = 3,
        .instances = 1,
    };
    packet_next(ORDER_TABLES)->flag = false;
    rendering.disturbed = true;
}
