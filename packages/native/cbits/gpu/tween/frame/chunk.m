#import "gpu/tween/frame/frame.h"

#define CHUNK_LIMIT 0x8000
#define CHUNK_WORDS 16
#define CHUNK_BYTES 256
#define TURN_COUNT  8

struct chunk {
    uint64_t now;
    uint64_t before;
    uint64_t older;
    uint64_t kept;
    uint64_t made;
    uint32_t count;
    uint32_t place;
    uint32_t guessed;
    uint32_t rows;
    uint32_t light;
    uint32_t known;
};

static struct {
    __strong id<MTLBuffer> buffer;
    __strong id<MTLComputePipelineState> kernel;
    uint32_t count;
} chunks;

void chunks_create(void)
{
    uint64_t size = TURN_COUNT * CHUNK_LIMIT * sizeof(struct chunk);
    chunks.buffer = metal_buffer(size, MTLResourceStorageModeShared);
    chunks.kernel = metal_kernel(@"tween");
}

static uint32_t first_chunk(void)
{
    return tween_turn % TURN_COUNT * CHUNK_LIMIT;
}

static uint64_t carve(struct arena *arena, uint32_t size)
{
    uint64_t start = arena->used;
    uint64_t end = start + align_up(size, CHUNK_BYTES);
    if (end > arena->buffer.length) {
        return 0;
    }

    arena->used = end;
    return arena->buffer.gpuAddress + start;
}

static uint64_t moved(uint64_t address, uint64_t offset)
{
    return address ? address + offset : 0;
}

static uint32_t rows_in(uint64_t bytes)
{
    return smaller((uint32_t) (bytes + 15) / 16, CHUNK_WORDS);
}

static struct chunk chunk_at(const struct constants *block, uint32_t offset)
{
    const struct constants *before = block->before;
    const struct constants *older = before ? before->before : NULL;
    uint32_t known = before && before->kept ? before->size : 0;
    bool lasting = known && older && older->size >= known;
    return (struct chunk) {
        .now = block->address + offset,
        .before = known ? before->kept + offset : 0,
        .older = lasting ? moved(older->kept, offset) : 0,
        .kept = block->kept + offset,
        .made = moved(block->made, offset),
        .count = rows_in(block->size - offset),
        .place = offset / CHUNK_BYTES,
        .guessed = block->guessed,
        .rows = block->size / 16,
        .light = block->uses == block->depth_uses,
        .known = rows_in(known > offset ? known - offset : 0),
    };
}

void chunks_add(struct constants *block)
{
    uint32_t count = (block->size + CHUNK_BYTES - 1) / CHUNK_BYTES;
    uint64_t kept = carve(&frames.now->kept, block->size);
    if (!kept || chunks.count + count > CHUNK_LIMIT) {
        return;
    }

    block->kept = kept;
    if (block->before && block->before->kept) {
        block->made = carve(&frames.made, block->size);
    }
    struct chunk *list =
        (struct chunk *) chunks.buffer.contents + first_chunk();
    for (uint32_t i = 0; i < count; i++) {
        list[chunks.count++] = chunk_at(block, i * CHUNK_BYTES);
    }
}

void chunks_encode(void)
{
    if (!chunks.count) {
        return;
    }

    [encoder.tables[TABLE_KERNEL] setAddress:chunks.buffer.gpuAddress
        + first_chunk() * sizeof(struct chunk)
                                     atIndex:0];
    [encoder.compute setComputePipelineState:chunks.kernel];
    [encoder.compute dispatchThreads:MTLSizeMake(CHUNK_WORDS, chunks.count, 1)
               threadsPerThreadgroup:MTLSizeMake(CHUNK_WORDS, 8, 1)];
    chunks.count = 0;
}
