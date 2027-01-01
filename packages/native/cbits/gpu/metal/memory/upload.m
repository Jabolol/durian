#include <stdatomic.h>

#import "gpu/metal/private.h"

#define UPLOAD_BYTES  0x2000000ull
#define STAGING_BYTES 0x4000000ull

struct ring {
    __strong id<MTLBuffer> buffer;
    struct block whole;
    uint64_t size;
    uint64_t head;
    _Atomic uint64_t tail;
};

static struct ring upload;
static struct ring staging;
static uint64_t frame_end;

static struct block block_of(id<MTLBuffer> buffer)
{
    return (struct block) {
        .bytes = buffer.contents,
        .address = buffer.gpuAddress,
        .buffer = buffer,
    };
}

static void create(
    struct ring *ring, uint64_t size, MTLResourceOptions options)
{
    ring->buffer = metal_buffer(size, options);
    ring->whole = block_of(ring->buffer);
    ring->size = size;
}

void uploads_create(void)
{
    create(&upload, UPLOAD_BYTES, MTLResourceStorageModeShared);
    create(&staging, STAGING_BYTES, MTLResourceStorageModePrivate);
}

uint64_t uploads_end(void)
{
    return metal.smooth ? frame_end : upload.head;
}

void uploads_release(uint64_t end)
{
    atomic_store(&upload.tail, end);
}

void metal_end_frame(void)
{
    garbage_end_frame();
    frame_end = upload.head;
}

void metal_break_frame(void)
{
    if (metal.smooth) {
        packet_next(ORDER_BREAK);
        metal_end_frame();
    }
}

static void wait_for_room(void)
{
    if (upload.head - frame_end > UPLOAD_BYTES / 2) {
        metal_break_frame();
    }
    metal_retire();
}

static struct block take(struct ring *ring, uint64_t size, uint64_t alignment)
{
    uint64_t start;
    for (;;) {
        start = align_up(ring->head, alignment);
        if (start % ring->size + size > ring->size) {
            start = align_up(start, ring->size);
        }
        if (start + size - atomic_load(&ring->tail) <= ring->size) {
            break;
        }
        wait_for_room();
    }

    ring->head = start + size;
    struct block block = ring->whole;
    block.offset = start % ring->size;
    block.bytes += block.offset;
    block.address += block.offset;
    return block;
}

void metal_reserve_upload(uint64_t size)
{
    while (upload.head + 2 * size - atomic_load(&upload.tail) > UPLOAD_BYTES) {
        wait_for_room();
    }
}

static struct block separate(uint64_t size, MTLResourceOptions options)
{
    id<MTLBuffer> buffer = metal_buffer(size, options);
    metal_discard(buffer);
    return block_of(buffer);
}

struct block metal_upload(uint64_t size, uint64_t alignment)
{
    if (size > UPLOAD_BYTES / 2) {
        return separate(size, MTLResourceStorageModeShared);
    }

    return take(&upload, size, alignment);
}

struct block metal_staging(uint64_t size)
{
    if (size > STAGING_BYTES / 2) {
        return separate(size, MTLResourceStorageModePrivate);
    }

    uint64_t turn = staging.head / STAGING_BYTES;
    atomic_store(&staging.tail, staging.head);
    struct block block = take(&staging, size, 256);
    if (staging.head / STAGING_BYTES != turn) {
        backend_submit();
    }

    return block;
}
