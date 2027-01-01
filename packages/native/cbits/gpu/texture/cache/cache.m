#import "gpu/texture/cache/cache.h"

#include <assert.h>

#define TEXTURE_COUNT 0x4000
#define MEMORY_BUDGET 0xc000000ull
#define IDLE_FRAMES   600
#define SWEEP_COUNT   64

static struct {
    struct texture textures[TEXTURE_COUNT];
    uint32_t count;
    uint32_t sweep;
    uint64_t bytes;
} cache;

uint64_t textures_generation;

static void allocate(struct texture *texture, MTLTextureUsage usage)
{
    const struct image *image = &texture->image;
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor new];
    descriptor.textureType = image_type(image);
    descriptor.pixelFormat = image->format.pixel;
    descriptor.width = image->width;
    descriptor.height = image->height;
    descriptor.depth = image->depth;
    descriptor.arrayLength = image->layers;
    descriptor.mipmapLevelCount = image->levels;
    descriptor.sampleCount = image->samples;
    descriptor.usage = usage;
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.hazardTrackingMode = MTLHazardTrackingModeUntracked;
    texture->metal = metal_texture(descriptor);
    texture->generation = ++textures_generation;
    texture->stale = (1u << image->levels) - 1;
    texture->fresh = texture->stale;
    cache.bytes += texture->metal.allocatedSize;
}

static void discard(struct texture *texture)
{
    views_drop(texture);
    cache.bytes -= texture->metal.allocatedSize;
    metal_discard(texture->metal);
    texture->metal = nil;
    texture->generation = ++textures_generation;
}

void texture_allow(struct texture *texture, MTLTextureUsage usage)
{
    MTLTextureUsage allowed = texture->metal.usage;
    if (!(allowed & usage)) {
        texture_save(texture);
        discard(texture);
        allocate(texture, allowed | usage);
    }
}

struct texture *texture_create(
    const struct image *image, MTLTextureUsage usage)
{
    uint32_t slot = 0;
    while (slot < TEXTURE_COUNT && cache.textures[slot].metal) {
        slot++;
    }
    assert(slot < TEXTURE_COUNT && "out of texture slots");
    cache.count = larger(cache.count, slot + 1);

    struct texture *texture = &cache.textures[slot];
    *texture = (struct texture) {.image = *image, .used = metal.frames};
    for (uint32_t i = 0; i < image->levels; i++) {
        texture->parts[i].level = image_level(image, i);
    }
    usage |= MTLTextureUsageShaderRead;
    if (image->format.texel.width == 1) {
        usage |= MTLTextureUsagePixelFormatView;
    }
    allocate(texture, usage);
    buckets_link(texture);

    return texture;
}

void texture_retire(struct texture *texture)
{
    texture_save(texture);
    buckets_unlink(texture);
    discard(texture);
}

bool texture_idle(const struct texture *texture)
{
    return texture->used + IDLE_FRAMES < metal.frames;
}

void textures_begin(void)
{
    if (cache.bytes < MEMORY_BUDGET) {
        return;
    }

    for (uint32_t i = 0; i < SWEEP_COUNT; i++) {
        struct texture *texture = &cache.textures[cache.sweep++ % cache.count];
        if (texture->metal && texture_idle(texture)) {
            texture_retire(texture);
        }
    }
}

void textures_evict(uint64_t offset, uint64_t size)
{
    struct found found = buckets_collect(range_at(offset, size));
    if (found.count) {
        pass_end();
    }
    for (uint32_t i = 0; i < found.count; i++) {
        texture_retire(found.textures[i]);
    }
    buckets_forget(found);
}
