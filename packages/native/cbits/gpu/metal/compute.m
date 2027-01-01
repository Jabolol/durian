#include <string.h>

#import "gpu/metal/metal.h"

static bool computing;
static bool preluding;

void metal_compute(void)
{
    if (computing || preluding) {
        return;
    }

    pass_end();
    metal_record();
    metal.dispatches++;
    computing = true;
    packet_next(ORDER_COMPUTE);
}

void metal_prelude(bool open)
{
    metal_record();
    preluding = open;
    packet_next(ORDER_PRELUDE)->flag = open;
}

void metal_barrier(void)
{
    metal_compute();
    packet_next(ORDER_BARRIER);
}

void metal_end_compute(void)
{
    if (computing) {
        computing = false;
        stream_end();
    }
}

void metal_dispatch(id<MTLComputePipelineState> pipeline,
    const uint64_t *addresses, uint32_t count, const void *parameters,
    uint32_t size, MTLSize threads)
{
    struct block block = metal_upload(size, 16);
    memcpy(block.bytes, parameters, size);
    metal_compute();
    for (uint32_t i = 0; i < count; i++) {
        stream_address(TABLE_KERNEL, i, addresses[i]);
    }
    stream_address(TABLE_KERNEL, count, block.address);

    NSUInteger width = pipeline.threadExecutionWidth;
    NSUInteger height = MIN(pipeline.maxTotalThreadsPerThreadgroup / width, 8);
    MTLSize group = threads.height > 1 ? MTLSizeMake(width, height, 1)
                                       : MTLSizeMake(width * height, 1, 1);
    packet_next(ORDER_DISPATCH)->dispatch =
        (struct dispatch) {pipeline, threads, group};
}
