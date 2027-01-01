#include <assert.h>

#import "gpu/stream/encode/encoder.h"

#define ANY_STAGE (MTLStageFragment | COMPUTE_STAGES)

struct encoder encoder;

static bool residency_changed;

id<MTL4ArgumentTable> stream_table(
    NSUInteger buffers, NSUInteger textures, bool strides)
{
    MTL4ArgumentTableDescriptor *descriptor =
        [MTL4ArgumentTableDescriptor new];
    descriptor.maxBufferBindCount = buffers;
    descriptor.maxTextureBindCount = textures;
    descriptor.maxSamplerStateBindCount = 1;
    descriptor.supportAttributeStrides = strides;
    id<MTL4ArgumentTable> table =
        [metal.device newArgumentTableWithDescriptor:descriptor error:nil];
    assert(table && "failed to create an argument table");
    return table;
}

static void create_tables(__strong id<MTL4ArgumentTable> *tables)
{
    tables[TABLE_VERTEX] = stream_table(BUFFER_SLOTS, TEXTURE_SLOTS, true);
    tables[TABLE_PIXEL] = stream_table(BUFFER_SLOTS, TEXTURE_SLOTS, false);
    tables[TABLE_KERNEL] = stream_table(BUFFER_SLOTS, 1, false);
    tables[TABLE_QUAD] = stream_table(1, 1, false);
}

struct recorder recorder_create(void)
{
    return (struct recorder) {
        [metal.device newCommandAllocator],
        [metal.device newCommandBuffer],
    };
}

id<MTL4CommandBuffer> recorder_begin(const struct recorder *recorder)
{
    [recorder->allocator reset];
    [recorder->commands beginCommandBufferWithAllocator:recorder->allocator];
    return recorder->commands;
}

void encoder_create(void)
{
    create_tables(encoder.tables);
    if (metal.smooth) {
        create_tables(encoder.spares);
    }
    for (uint32_t i = 0; i < BATCH_COUNT; i++) {
        encoder.batches[i] = recorder_create();
        encoder.preludes[i] = recorder_create();
    }
}

void encoder_swap(void)
{
    for (uint32_t i = 0; i < TABLE_COUNT; i++) {
        id<MTL4ArgumentTable> table = encoder.tables[i];
        encoder.tables[i] = encoder.spares[i];
        encoder.spares[i] = table;
    }
}

static id<MTL4CommandBuffer> commands(void)
{
    const struct recorder *recorder = &encoder.batches[encoder.batch];
    if (encoder.recording) {
        return recorder->commands;
    }

    encoder.recording = true;
    return recorder_begin(recorder);
}

void encode_pass(
    MTL4RenderPassDescriptor *descriptor, bool quad, bool dispatched)
{
    encoder.skipping = false;
    encoder.render =
        [commands() renderCommandEncoderWithDescriptor:descriptor];
    assert(encoder.render && "failed to start a render pass");
    [encoder.render barrierAfterQueueStages:ANY_STAGE
                               beforeStages:MTLStageFragment
                          visibilityOptions:DEVICE];
    if (dispatched) {
        [encoder.render barrierAfterQueueStages:COMPUTE_STAGES
                                   beforeStages:MTLStageVertex
                              visibilityOptions:DEVICE];
    }
    encode_tables(quad);
}

void encode_tables(bool quad)
{
    enum table vertices = quad ? TABLE_QUAD : TABLE_VERTEX;
    enum table pixels = quad ? TABLE_QUAD : TABLE_PIXEL;
    [encoder.render setArgumentTable:encoder.tables[vertices]
                            atStages:MTLRenderStageVertex];
    [encoder.render setArgumentTable:encoder.tables[pixels]
                            atStages:MTLRenderStageFragment];
}

static id<MTL4ComputeCommandEncoder> compute_on(id<MTL4CommandBuffer> buffer)
{
    id<MTL4ComputeCommandEncoder> compute = [buffer computeCommandEncoder];
    [compute barrierAfterQueueStages:MTLStageVertex | ANY_STAGE
                        beforeStages:COMPUTE_STAGES
                   visibilityOptions:DEVICE];
    [compute setArgumentTable:encoder.tables[TABLE_KERNEL]];
    return compute;
}

void encode_compute(void)
{
    encoder.compute = compute_on(commands());
}

void encode_prelude(bool open)
{
    if (open && !encoder.prelude) {
        encoder.prelude =
            compute_on(recorder_begin(&encoder.preludes[encoder.batch]));
    }

    id<MTL4ComputeCommandEncoder> other = encoder.compute;
    encoder.compute = encoder.prelude;
    encoder.prelude = other;
}

void encode_release(id<MTL4ComputeCommandEncoder> compute)
{
    [compute barrierAfterStages:COMPUTE_STAGES
              beforeQueueStages:MTLStageVertex | ANY_STAGE
              visibilityOptions:DEVICE];
}

void encode_end(void)
{
    [encoder.render endEncoding];
    [encoder.compute endEncoding];
    encoder.render = nil;
    encoder.compute = nil;
}

void stream_reside(id<MTLAllocation> allocation, bool resident)
{
    if (resident) {
        [metal.residency addAllocation:allocation];
    } else if (((id<MTLResource>) allocation).heap) {
        return;
    } else {
        [metal.residency removeAllocation:allocation];
    }
    residency_changed = true;
}

void encode_commit(uint64_t serial)
{
    if (residency_changed) {
        [metal.residency commit];
        residency_changed = false;
    }

    id<MTL4CommandBuffer> list[2];
    NSUInteger count = 0;
    [commands() endCommandBuffer];
    encoder.recording = false;
    if (encoder.prelude) {
        encode_release(encoder.prelude);
        [encoder.prelude endEncoding];
        encoder.prelude = nil;
        list[count++] = encoder.preludes[encoder.batch].commands;
        [list[0] endCommandBuffer];
    }
    list[count++] = encoder.batches[encoder.batch].commands;
    encoder.batch = (encoder.batch + 1) % BATCH_COUNT;

    MTL4CommitOptions *options = [MTL4CommitOptions new];
    [options addFeedbackHandler:^(id<MTL4CommitFeedback> feedback) {
        if (feedback.error) {
            gpu_report("%s", feedback.error.description.UTF8String);
        }
    }];
    [metal.queue commit:list count:count options:options];
    [metal.queue signalEvent:metal.committed value:serial];
}
