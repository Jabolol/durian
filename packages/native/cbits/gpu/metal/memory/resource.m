#include <assert.h>

#import "gpu/metal/private.h"

#define HEAP_BYTES    0x2000000ull
#define HEAP_LIMIT    64
#define GARBAGE_LIMIT 0x4000

static struct {
    __strong id<MTLHeap> list[HEAP_LIMIT];
    uint32_t count;
} heaps;

struct item {
    CFTypeRef object;
    uint64_t serial;
};

static struct {
    struct item items[GARBAGE_LIMIT];
    uint32_t head;
    uint32_t tail;
    uint32_t frame;
} garbage;

void garbage_end_frame(void)
{
    for (; garbage.frame != garbage.tail; garbage.frame++) {
        garbage.items[garbage.frame % GARBAGE_LIMIT].serial = metal.serial;
    }
}

void garbage_collect(void)
{
    uint64_t completed = metal_completed();
    for (; garbage.head != garbage.tail; garbage.head++) {
        const struct item *item = &garbage.items[garbage.head % GARBAGE_LIMIT];
        if (item->serial > completed) {
            return;
        }

        packet_next(ORDER_DISCARD)->object = item->object;
    }
}

void metal_discard(id<MTLAllocation> allocation)
{
    if (!allocation) {
        return;
    }
    if (garbage.tail - garbage.head == GARBAGE_LIMIT) {
        metal_break_frame();
        backend_finish();
        garbage_collect();
    }

    garbage.items[garbage.tail++ % GARBAGE_LIMIT] = (struct item) {
        .object = CFBridgingRetain(allocation),
        .serial = metal.smooth ? UINT64_MAX : metal.serial,
    };
}

id<MTLBuffer> metal_buffer(uint64_t size, MTLResourceOptions options)
{
    options |= MTLResourceHazardTrackingModeUntracked;
    id<MTLBuffer> buffer = [metal.device newBufferWithLength:size
                                                     options:options];
    assert(buffer && "failed to allocate a buffer");
    packet_object(ORDER_ADOPT, buffer);
    return buffer;
}

static id<MTLHeap> create_heap(void)
{
    MTLHeapDescriptor *descriptor = [MTLHeapDescriptor new];
    descriptor.size = HEAP_BYTES;
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.hazardTrackingMode = MTLHazardTrackingModeUntracked;
    id<MTLHeap> heap = [metal.device newHeapWithDescriptor:descriptor];
    assert(heap && "failed to create a heap");
    packet_object(ORDER_ADOPT, heap);
    return heap;
}

id<MTLTexture> metal_texture(MTLTextureDescriptor *descriptor)
{
    MTLSizeAndAlign room =
        [metal.device heapTextureSizeAndAlignWithDescriptor:descriptor];
    bool small = !(descriptor.usage & MTLTextureUsageRenderTarget)
        && room.size <= HEAP_BYTES / 16;
    id<MTLTexture> texture = nil;
    for (uint32_t i = heaps.count; small && !texture && i-- > 0;) {
        texture = [heaps.list[i] newTextureWithDescriptor:descriptor];
    }
    if (small && !texture && heaps.count < HEAP_LIMIT) {
        heaps.list[heaps.count] = create_heap();
        texture =
            [heaps.list[heaps.count++] newTextureWithDescriptor:descriptor];
    }
    if (!texture) {
        texture = [metal.device newTextureWithDescriptor:descriptor];
        assert(texture && "failed to create a texture");
        packet_object(ORDER_ADOPT, texture);
    }

    return texture;
}
