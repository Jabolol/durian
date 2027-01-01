#import "gpu/stream/encode/encoder.h"
#import "gpu/tween/tween.h"

static void bind(const struct packet *packet)
{
    id<MTL4ArgumentTable> table = encoder.tables[packet->table];
    uint32_t index = packet->index;
    switch (packet->order) {
        case ORDER_VERTICES:
            [table setAddress:packet->segment.address
                attributeStride:packet->segment.bytes
                        atIndex:index];
            return;
        case ORDER_ADDRESS:
            [table setAddress:packet->segment.address atIndex:index];
            return;
        case ORDER_TEXTURE:
            [table setTexture:packet->resource atIndex:index];
            return;
        default: [table setSamplerState:packet->resource atIndex:index];
    }
}

static void fill(const struct blit *blit)
{
    [encoder.compute
             copyFromBuffer:blit->buffer
               sourceOffset:blit->offset
          sourceBytesPerRow:blit->line
        sourceBytesPerImage:(NSUInteger) blit->line * blit->rows
                 sourceSize:MTLSizeMake(blit->width, blit->height, blit->depth)
                  toTexture:blit->texture
           destinationSlice:blit->slice
           destinationLevel:blit->level
          destinationOrigin:MTLOriginMake(0, 0, 0)
                    options:blit->option];
}

static void drain(const struct blit *blit)
{
    MTLSize size = MTLSizeMake(blit->width, blit->height, blit->depth);
    [encoder.compute copyFromTexture:blit->texture
                         sourceSlice:blit->slice
                         sourceLevel:blit->level
                        sourceOrigin:MTLOriginMake(0, 0, 0)
                          sourceSize:size
                            toBuffer:blit->buffer
                   destinationOffset:blit->offset
              destinationBytesPerRow:blit->line
            destinationBytesPerImage:(NSUInteger) blit->line * blit->rows
                             options:blit->option];
}

static void copy(const struct packet *packet)
{
    id<MTLTexture> source = CFBridgingRelease(packet->object);
    id<MTLTexture> target = CFBridgingRelease(packet->target);
    source = packet->flag ? tween_texture(source) : source;
    [encoder.compute copyFromTexture:source toTexture:target];
}

static void dispatch(const struct dispatch *dispatch)
{
    [encoder.compute setComputePipelineState:dispatch->pipeline];
    [encoder.compute dispatchThreads:dispatch->threads
               threadsPerThreadgroup:dispatch->group];
}

void encode_packet(const struct packet *packet)
{
    CFTypeRef object = packet->object;
    bool flag = packet->flag;
    switch (packet->order) {
        case ORDER_ADDRESS:
        case ORDER_VERTICES:
        case ORDER_TEXTURE:
        case ORDER_SAMPLER: bind(packet); return;
        case ORDER_PASS:
            encode_pass(CFBridgingRelease(object), false, flag);
            return;
        case ORDER_QUAD:
            encode_pass(CFBridgingRelease(object), true, false);
            return;
        case ORDER_END: encode_end(); return;
        case ORDER_COMPUTE: encode_compute(); return;
        case ORDER_PRELUDE: encode_prelude(flag); return;
        case ORDER_BARRIER:
            [encoder.compute barrierAfterEncoderStages:COMPUTE_STAGES
                                   beforeEncoderStages:COMPUTE_STAGES
                                     visibilityOptions:DEVICE];
            return;
        case ORDER_DISPATCH: dispatch(&packet->dispatch); return;
        case ORDER_FILL: fill(&packet->blit); return;
        case ORDER_DRAIN: drain(&packet->blit); return;
        case ORDER_COPY: copy(packet); return;
        case ORDER_ADOPT:
        case ORDER_DISCARD:
            stream_reside(
                CFBridgingRelease(object), packet->order == ORDER_ADOPT);
            return;
        case ORDER_VIEW: CFRelease(object); return;
        case ORDER_TWEEN: tween_replay(flag); return;
        case ORDER_BREAK: tween_break(); return;
        case ORDER_COMMIT: encode_commit(packet->serial); return;
        default: encode_drawing(packet);
    }
}
