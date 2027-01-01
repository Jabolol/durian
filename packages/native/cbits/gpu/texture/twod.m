#include <simd/simd.h>
#include <string.h>

#include "gpu/cache.h"
#include "gpu/command/maxwell.h"
#import "gpu/texture/texture.h"

#define SAMPLE_CORNER   1
#define SAMPLE_BILINEAR 0x10
#define FRACTION        4294967296.0

struct corners {
    simd_float4 target;
    simd_float2 origin;
    simd_float2 along_x;
    simd_float2 along_y;
};

static struct {
    struct cache pipelines;
    __strong id<MTLSamplerState> samplers[2];
} blitter;

void twod_create(void)
{
    for (uint32_t i = 0; i < 2; i++) {
        MTLSamplerDescriptor *sampler = [MTLSamplerDescriptor new];
        sampler.supportArgumentBuffers = YES;
        sampler.minFilter = (MTLSamplerMinMagFilter) i;
        sampler.magFilter = (MTLSamplerMinMagFilter) i;
        blitter.samplers[i] =
            [metal.device newSamplerStateWithDescriptor:sampler];
    }
}

static id<MTLRenderPipelineState> create(MTLPixelFormat pixel)
{
    MTL4RenderPipelineDescriptor *descriptor =
        [MTL4RenderPipelineDescriptor new];
    descriptor.vertexFunctionDescriptor =
        metal_function(metal.library, @"present_corner");
    descriptor.fragmentFunctionDescriptor =
        metal_function(metal.library, @"blit_pixel");
    descriptor.colorAttachments[0].pixelFormat = pixel;
    return metal_pipeline(descriptor, nil);
}

static simd_double2 fixed(const uint32_t *registers)
{
    return (simd_double2) {
        (int32_t) registers[1] + registers[0] / FRACTION,
        (int32_t) registers[3] + registers[2] / FRACTION,
    };
}

static struct corners corners_of(const uint32_t *registers,
    const struct image *source, const struct image *target)
{
    simd_double2 step = fixed(registers + TWOD_STEP_X_FRACTION);
    simd_double2 from = fixed(registers + TWOD_SOURCE_X_FRACTION);
    simd_double2 to = {(int32_t) registers[TWOD_TARGET_X],
        (int32_t) registers[TWOD_TARGET_Y]};
    simd_double2 size = {
        registers[TWOD_TARGET_WIDTH], registers[TWOD_TARGET_HEIGHT]};
    if (registers[TWOD_SAMPLE_MODE] & SAMPLE_CORNER) {
        from -= step / 2;
    }

    simd_double2 texels = {source->width, source->height};
    simd_double2 pixels = {target->width, target->height};
    simd_float2 along = simd_float(size * step / texels);
    simd_double2 low = to / pixels * 2;
    simd_double2 high = (to + size) / pixels * 2;
    return (struct corners) {
        .target = simd_float(
            (simd_double4) {low.x - 1, 1 - low.y, high.x - 1, 1 - high.y}),
        .origin = simd_float(from / texels),
        .along_x = {along.x, 0},
        .along_y = {0, along.y},
    };
}

static MTLScissorRect clip_of(
    const uint32_t *registers, const struct image *image)
{
    if (!(registers[TWOD_CLIP_ENABLE] & 1)) {
        return (MTLScissorRect) {0, 0, image->width, image->height};
    }

    uint32_t x = smaller(registers[TWOD_CLIP_X], image->width);
    uint32_t y = smaller(registers[TWOD_CLIP_Y], image->height);
    return (MTLScissorRect) {
        x,
        y,
        smaller(registers[TWOD_CLIP_WIDTH], image->width - x),
        smaller(registers[TWOD_CLIP_HEIGHT], image->height - y),
    };
}

static void draw(id<MTLTexture> source, id<MTLTexture> target,
    struct corners corners, MTLScissorRect clip, bool smooth)
{
    MTLPixelFormat pixel = target.pixelFormat;
    __strong id *state = cache_slot(&blitter.pipelines, &pixel, sizeof(pixel));
    *state = *state ? *state : create(pixel);
    if (!*state) {
        return;
    }

    struct block block = metal_upload(sizeof(corners), 16);
    memcpy(block.bytes, &corners, sizeof(corners));
    metal_end_compute();
    MTL4RenderPassDescriptor *pass = [MTL4RenderPassDescriptor new];
    pass.colorAttachments[0].texture = target;
    pass.colorAttachments[0].loadAction = MTLLoadActionLoad;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    metal_record();
    packet_object(ORDER_QUAD, pass);
    stream_address(TABLE_QUAD, 0, block.address);
    packet_slot(ORDER_TEXTURE, TABLE_QUAD, 0)->resource = source.gpuResourceID;
    packet_slot(ORDER_SAMPLER, TABLE_QUAD, 0)->resource =
        blitter.samplers[smooth].gpuResourceID;
    packet_object(ORDER_STATE, *state);
    packet_next(ORDER_SCISSOR)->scissor = clip;
    packet_next(ORDER_DRAW)->mesh = (struct mesh) {
        .primitive = MTLPrimitiveTypeTriangleStrip,
        .count = 4,
        .instances = 1,
    };
    stream_end();
}

static bool describe(const uint32_t *registers, struct image *image)
{
    *image = image_flat(format_color_target(registers[0]), registers[6],
        registers[7], registers[2]);
    image->pitch = registers[1] & 1 ? registers[5] : 0;
    if (!image_locate(image, pointer_at(registers + 8), registers[4])) {
        gpu_report("no blit surface of format %#x", registers[0]);
        return false;
    }

    return true;
}

static void blit(const uint32_t *registers)
{
    struct image source;
    struct image target;
    if (!describe(registers + TWOD_SOURCE, &source)
        || !describe(registers + TWOD_TARGET, &target)) {
        return;
    }

    MTLScissorRect clip = clip_of(registers, &target);
    if (!clip.width || !clip.height) {
        return;
    }

    pass_end();
    texture_find(&source, false);
    struct placement written = texture_find(&target, true);
    struct placement read = texture_find(&source, false);
    texture_refresh(read.texture, read.level, 1, false);
    texture_refresh(written.texture, written.level, 1, false);
    MTLTextureSwizzleChannels swizzle = MTLTextureSwizzleChannelsDefault;
    if (source.format.texel.components == 1) {
        swizzle.green = MTLTextureSwizzleZero;
    }
    draw(placement_view(read, &source, swizzle),
        placement_view(written, &target, MTLTextureSwizzleChannelsDefault),
        corners_of(registers, &source, &target), clip,
        registers[TWOD_SAMPLE_MODE] & SAMPLE_BILINEAR);
    texture_written(written.texture, written.level);
}

void twod_write(struct channel *channel, uint32_t method, uint32_t value)
{
    uint32_t *registers = channel->registers[ENGINE_TWOD];
    registers[method] = value;
    if (method == TWOD_SOURCE_Y) {
        @autoreleasepool {
            blit(registers);
        }
    }
}
