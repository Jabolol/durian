#include <assert.h>

#import "gpu/present/present.h"

#define TURNS_KEPT    2
#define TURNS_RESTING 240

static struct {
    __strong id<MTLSharedEvent> done;
    struct {
        __strong id<MTLTexture> texture;
        uint64_t turn;
    } pictures[PICTURE_COUNT];
} pool;

void pool_create(void)
{
    pool.done = [metal.device newSharedEvent];
    assert(pool.done && "failed to create the pictures");
}

static uint32_t free_slot(void)
{
    while (true) {
        uint64_t done = pool.done.signaledValue;
        for (uint32_t i = 0; i < PICTURE_COUNT; i++) {
            uint64_t turn = pool.pictures[i].turn;
            if (!turn || turn + TURNS_KEPT <= done) {
                return i;
            }
        }
        metal_await(pool.done, done + 1);
    }
}

static void replace(uint32_t slot, id<MTLTexture> picture)
{
    if (pool.pictures[slot].texture) {
        [projector.residency removeAllocation:pool.pictures[slot].texture];
    }
    if (picture) {
        [projector.residency addAllocation:picture];
    }
    [projector.residency commit];
    pool.pictures[slot].texture = picture;
}

static void drop_resting(uint64_t turn)
{
    for (uint32_t i = 0; i < PICTURE_COUNT; i++) {
        if (pool.pictures[i].texture
            && pool.pictures[i].turn + TURNS_RESTING < turn) {
            replace(i, nil);
            pool.pictures[i].turn = 0;
        }
    }
}

static bool fits(id<MTLTexture> picture, id<MTLTexture> source)
{
    return picture && picture.width == source.width
        && picture.height == source.height
        && picture.pixelFormat == source.pixelFormat;
}

static id<MTLTexture> create_picture(id<MTLTexture> source)
{
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:source.pixelFormat
                                     width:source.width
                                    height:source.height
                                 mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModePrivate;
    id<MTLTexture> picture =
        [metal.device newTextureWithDescriptor:descriptor];
    assert(picture && "failed to create a picture");
    return picture;
}

uint32_t pool_take(id<MTLTexture> source, uint64_t turn)
{
    uint32_t slot = free_slot();
    if (!fits(pool.pictures[slot].texture, source)) {
        replace(slot, create_picture(source));
    }

    pool.pictures[slot].turn = turn;
    drop_resting(turn);
    return slot;
}

id<MTLTexture> pool_picture(uint32_t slot)
{
    return pool.pictures[slot].texture;
}

void pool_finish(uint64_t turn)
{
    [projector.queue signalEvent:pool.done value:turn];
}
