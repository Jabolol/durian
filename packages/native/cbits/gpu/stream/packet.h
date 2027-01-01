#pragma once

#import <Metal/Metal.h>

enum table {
    TABLE_VERTEX,
    TABLE_PIXEL,
    TABLE_KERNEL,
    TABLE_QUAD,
    TABLE_COUNT,
};

enum order {
    ORDER_ADDRESS,
    ORDER_VERTICES,
    ORDER_TEXTURE,
    ORDER_SAMPLER,
    ORDER_PASS,
    ORDER_QUAD,
    ORDER_STATE,
    ORDER_DEPTH,
    ORDER_TABLES,
    ORDER_STENCIL,
    ORDER_VIEWPORT,
    ORDER_SCISSOR,
    ORDER_RASTER,
    ORDER_BLEND_COLOR,
    ORDER_DRAW,
    ORDER_FOLLOW,
    ORDER_END,
    ORDER_PIPELINE,
    ORDER_COUNT_SAMPLES,
    ORDER_COMPUTE,
    ORDER_PRELUDE,
    ORDER_BARRIER,
    ORDER_DISPATCH,
    ORDER_FILL,
    ORDER_DRAIN,
    ORDER_COPY,
    ORDER_ADOPT,
    ORDER_DISCARD,
    ORDER_VIEW,
    ORDER_TWEEN,
    ORDER_BREAK,
    ORDER_COMMIT,
};

struct segment {
    uint64_t address;
    uint32_t bytes;
};

struct stencil {
    uint32_t front;
    uint32_t back;
};

struct raster {
    MTLCullMode cull;
    MTLWinding winding;
    MTLTriangleFillMode fill;
    MTLDepthClipMode clip;
    float bias;
    float slope;
    float clamp;
};

struct mesh {
    uint64_t arguments;
    uint64_t indices;
    uint32_t index_bytes;
    uint32_t index_count;
    uint32_t first;
    uint32_t count;
    uint32_t instances;
    uint32_t base_instance;
    int32_t base_vertex;
    uint8_t primitive;
    uint8_t index_type;
};

struct dispatch {
    __unsafe_unretained id<MTLComputePipelineState> pipeline;
    MTLSize threads;
    MTLSize group;
};

struct blit {
    __unsafe_unretained id<MTLBuffer> buffer;
    __unsafe_unretained id<MTLTexture> texture;
    uint64_t offset;
    uint32_t line;
    uint32_t rows;
    uint32_t width;
    uint32_t height;
    uint16_t depth;
    uint16_t slice;
    uint8_t level;
    uint8_t option;
};

struct packet {
    _Alignas(64) uint8_t order;
    uint8_t table;
    bool flag;
    uint32_t index;
    union {
        struct segment segment;
        MTLResourceID resource;
        struct {
            CFTypeRef object;
            CFTypeRef target;
        };
        const struct pipeline *pipeline;
        struct stencil stencil;
        MTLViewport viewport;
        MTLScissorRect scissor;
        struct raster raster;
        float color[4];
        struct mesh mesh;
        struct dispatch dispatch;
        struct blit blit;
        uint64_t serial;
    };
};

_Static_assert(sizeof(struct packet) == 64, "a packet fills half a line");

struct packet *packet_next(enum order order);
struct packet *packet_slot(enum order order, enum table table, uint32_t index);
struct packet *packet_object(enum order order, id object);
void packet_publish(void);

void stream_create(void);
void stream_address(enum table table, uint32_t index, uint64_t address);
void stream_end(void);
void stream_reside(id<MTLAllocation> allocation, bool resident);
id<MTL4ArgumentTable> stream_table(
    NSUInteger buffers, NSUInteger textures, bool strides);
