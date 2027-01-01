#import "gpu/shader/pipeline.h"
#import "gpu/stream/encode/encoder.h"

static void set_state(id<MTLRenderPipelineState> state)
{
    encoder.skipping = !state;
    if (state) {
        [encoder.render setRenderPipelineState:state];
    }
}

static void set_raster(const struct raster *raster)
{
    [encoder.render setCullMode:raster->cull];
    [encoder.render setFrontFacingWinding:raster->winding];
    [encoder.render setTriangleFillMode:raster->fill];
    [encoder.render setDepthClipMode:raster->clip];
    [encoder.render setDepthBias:raster->bias
                      slopeScale:raster->slope
                           clamp:raster->clamp];
}

static void draw_decided(const struct mesh *mesh)
{
    if (!mesh->indices) {
        [encoder.render drawPrimitives:mesh->primitive
                        indirectBuffer:mesh->arguments];
        return;
    }

    [encoder.render drawIndexedPrimitives:mesh->primitive
                                indexType:mesh->index_type
                              indexBuffer:mesh->indices
                        indexBufferLength:mesh->index_bytes
                           indirectBuffer:mesh->arguments];
}

static void draw(const struct mesh *mesh)
{
    if (encoder.skipping) {
        return;
    }
    if (mesh->arguments) {
        draw_decided(mesh);
        return;
    }
    if (!mesh->indices) {
        [encoder.render drawPrimitives:mesh->primitive
                           vertexStart:mesh->first
                           vertexCount:mesh->count
                         instanceCount:mesh->instances
                          baseInstance:mesh->base_instance];
        return;
    }

    [encoder.render drawIndexedPrimitives:mesh->primitive
                               indexCount:mesh->index_count
                                indexType:mesh->index_type
                              indexBuffer:mesh->indices
                        indexBufferLength:mesh->index_bytes
                            instanceCount:mesh->instances
                               baseVertex:mesh->base_vertex
                             baseInstance:mesh->base_instance];
}

void encode_drawing(const struct packet *packet)
{
    id<MTL4RenderCommandEncoder> render = encoder.render;
    const float *color = packet->color;
    switch (packet->order) {
        case ORDER_STATE: set_state(CFBridgingRelease(packet->object)); return;
        case ORDER_PIPELINE:
            set_state(pipeline_state(packet->pipeline));
            return;
        case ORDER_DEPTH:
            [render setDepthStencilState:CFBridgingRelease(packet->object)];
            return;
        case ORDER_TABLES: encode_tables(packet->flag); return;
        case ORDER_STENCIL:
            [render setStencilFrontReferenceValue:packet->stencil.front
                               backReferenceValue:packet->stencil.back];
            return;
        case ORDER_VIEWPORT: [render setViewport:packet->viewport]; return;
        case ORDER_SCISSOR: [render setScissorRect:packet->scissor]; return;
        case ORDER_RASTER: set_raster(&packet->raster); return;
        case ORDER_BLEND_COLOR:
            [render setBlendColorRed:color[0]
                               green:color[1]
                                blue:color[2]
                               alpha:color[3]];
            return;
        case ORDER_FOLLOW:
            [render barrierAfterQueueStages:MTLStageFragment
                               beforeStages:MTLStageVertex
                          visibilityOptions:DEVICE];
            return;
        case ORDER_COUNT_SAMPLES:
            [render setVisibilityResultMode:packet->flag
                    ? MTLVisibilityResultModeCounting
                    : MTLVisibilityResultModeDisabled
                                     offset:packet->index];
            return;
        default: draw(&packet->mesh);
    }
}
