#include <assert.h>
#include <simd/simd.h>

#import "gpu/present/present.h"
#import "gpu/stream/encode/encoder.h"

#define GROUP_SIDE 16

struct corners {
    simd_float4 target;
    simd_float2 origin;
    simd_float2 along_x;
    simd_float2 along_y;
};

static struct {
    __strong id<MTLComputePipelineState> pipeline;
    __strong id<MTLSamplerState> sampler;
    __strong id<MTL4ArgumentTable> table;
    __strong id<MTLBuffer> corners;
    struct recorder recorders[SLOT_COUNT];
} painter;

void painter_create(void)
{
    painter.pipeline = metal_kernel(@"present");
    MTLSamplerDescriptor *sampler = [MTLSamplerDescriptor new];
    sampler.supportArgumentBuffers = YES;
    sampler.minFilter = MTLSamplerMinMagFilterLinear;
    sampler.magFilter = MTLSamplerMinMagFilterLinear;
    painter.sampler = [metal.device newSamplerStateWithDescriptor:sampler];
    painter.table = stream_table(1, 2, false);
    [painter.table setSamplerState:painter.sampler.gpuResourceID atIndex:0];
    painter.corners =
        [metal.device newBufferWithLength:SLOT_COUNT * sizeof(struct corners)
                                  options:MTLResourceStorageModeShared];
    assert(painter.corners && "failed to create the painter");
    [projector.residency addAllocation:painter.corners];
    for (uint32_t i = 0; i < SLOT_COUNT; i++) {
        painter.recorders[i] = recorder_create();
    }
}

static struct corners place(
    const struct durian_surface *surface, id<MTLTexture> target)
{
    simd_float2 size = {(float) surface->width, (float) surface->height};
    simd_float2 low = {(float) surface->crop_left, (float) surface->crop_top};
    simd_float2 high = {
        (float) surface->crop_right, (float) surface->crop_bottom};
    low /= size;
    high /= size;
    if (simd_any(high <= low)) {
        low = 0;
        high = 1;
    }

    bool turned = surface->transform & DURIAN_ROTATE_90;
    simd_float2 shown = (high - low) * size;
    float aspect = turned ? shown.y / shown.x : shown.x / shown.y;
    float wanted = (float) target.width / (float) target.height;
    float x = MIN(aspect / wanted, 1);
    float y = MIN(wanted / aspect, 1);

    simd_int2 flips = {surface->transform & DURIAN_FLIP_HORIZONTAL,
        surface->transform & DURIAN_FLIP_VERTICAL};
    simd_float2 first = simd_select(low, high, flips != 0);
    simd_float2 last = simd_select(high, low, flips != 0);
    simd_float2 along = last - first;
    return (struct corners) {
        .target = {-x, y, x, -y},
        .origin = {first.x, turned ? last.y : first.y},
        .along_x =
            turned ? (simd_float2) {0, -along.y} : (simd_float2) {along.x, 0},
        .along_y =
            turned ? (simd_float2) {along.x, 0} : (simd_float2) {0, along.y},
    };
}

void painter_paint(
    const struct showing *showing, uint32_t slot, id<MTLTexture> target)
{
    struct corners *corners = (struct corners *) painter.corners.contents;
    id<MTLTexture> picture = pool_picture(showing->picture);
    corners[slot] = place(&showing->surface, target);
    [painter.table
        setAddress:painter.corners.gpuAddress + slot * sizeof(*corners)
           atIndex:0];
    [painter.table setTexture:picture.gpuResourceID atIndex:0];
    [painter.table setTexture:target.gpuResourceID atIndex:1];

    id<MTL4CommandBuffer> commands = recorder_begin(&painter.recorders[slot]);
    id<MTL4ComputeCommandEncoder> compute = [commands computeCommandEncoder];
    [compute setComputePipelineState:painter.pipeline];
    [compute setArgumentTable:painter.table];
    [compute dispatchThreads:MTLSizeMake(target.width, target.height, 1)
        threadsPerThreadgroup:MTLSizeMake(GROUP_SIDE, GROUP_SIDE, 1)];
    [compute endEncoding];
    [commands endCommandBuffer];
    [projector.queue waitForEvent:metal.committed value:showing->serial];
    [projector.queue commit:&commands count:1];
}
