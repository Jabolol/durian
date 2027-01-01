#pragma once

#import "gpu/metal/metal.h"

#define COMPUTE_STAGES (MTLStageDispatch | MTLStageBlit)
#define DEVICE         MTL4VisibilityOptionDevice

struct recorder {
    __strong id<MTL4CommandAllocator> allocator;
    __strong id<MTL4CommandBuffer> commands;
};

extern struct encoder {
    __strong id<MTL4ArgumentTable> tables[TABLE_COUNT];
    __strong id<MTL4ArgumentTable> spares[TABLE_COUNT];
    struct recorder batches[BATCH_COUNT];
    struct recorder preludes[BATCH_COUNT];
    __strong id<MTL4RenderCommandEncoder> render;
    __strong id<MTL4ComputeCommandEncoder> compute;
    __strong id<MTL4ComputeCommandEncoder> prelude;
    uint32_t batch;
    bool recording;
    bool skipping;
} encoder;

struct recorder recorder_create(void);
id<MTL4CommandBuffer> recorder_begin(const struct recorder *recorder);

void encoder_create(void);
void encoder_swap(void);

void encode_packet(const struct packet *packet);
void encode_drawing(const struct packet *packet);
void encode_pass(
    MTL4RenderPassDescriptor *descriptor, bool quad, bool dispatched);
void encode_tables(bool quad);
void encode_compute(void);
void encode_prelude(bool open);
void encode_release(id<MTL4ComputeCommandEncoder> compute);
void encode_end(void);
void encode_commit(uint64_t serial);
