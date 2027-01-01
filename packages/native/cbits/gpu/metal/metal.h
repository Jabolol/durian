#pragma once

#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>

#include "gpu/gpu.h"
#include "gpu/metal/backend.h"
#import "gpu/stream/packet.h"

#define BUFFER_SLOTS  31
#define TEXTURE_SLOTS 128
#define COUNTER_LIMIT 0x2000
#define BATCH_COUNT   8

enum urgency {
    URGENCY_NOW,
    URGENCY_AHEAD,
    URGENCY_BEHIND,
};

struct block {
    uint8_t *bytes;
    uint64_t address;
    uint64_t offset;
    __unsafe_unretained id<MTLBuffer> buffer;
};

struct metal {
    __strong id<MTLDevice> device;
    __strong id<MTL4CommandQueue> queue;
    __strong id<MTLSharedEvent> committed;
    __strong id<MTL4Compiler> compiler;
    __strong id<MTLResidencySet> residency;
    __strong id<MTLLibrary> library;
    __strong id<MTLBuffer> ram;
    __strong id<MTLBuffer> pages;
    uint64_t ram_offset;
    uint64_t ram_size;
    uint64_t ram_base;
    uint64_t pages_address;
    uint64_t serial;
    uint64_t epoch;
    uint64_t dispatches;
    bool smooth;
    bool finishing;
    uint64_t frames;
};

extern struct metal metal;

struct block metal_upload(uint64_t size, uint64_t alignment);
struct block metal_staging(uint64_t size);
void metal_reserve_upload(uint64_t size);
id<MTLBuffer> metal_buffer(uint64_t size, MTLResourceOptions options);
id<MTLTexture> metal_texture(MTLTextureDescriptor *descriptor);
void metal_discard(id<MTLAllocation> allocation);
uint64_t metal_completed(void);
void metal_await(id<MTLSharedEvent> event, uint64_t value);
void metal_end_frame(void);

void metal_record(void);
void metal_compute(void);
void metal_prelude(bool open);
void metal_barrier(void);
void metal_end_compute(void);
void metal_ram_written(uint64_t offset, uint64_t size);
bool metal_is_writing(uint64_t offset, uint64_t size);
void metal_dispatch(id<MTLComputePipelineState> pipeline,
    const uint64_t *addresses, uint32_t count, const void *parameters,
    uint32_t size, MTLSize threads);
id<MTLLibrary> metal_library(const char *source, const char *end);
void metal_schedule(NSOperation *operation, enum urgency urgency);
MTL4LibraryFunctionDescriptor *metal_function(
    id<MTLLibrary> library, NSString *name);
id<MTLComputePipelineState> metal_kernel(NSString *name);
id<MTLRenderPipelineState> metal_pipeline(
    MTL4RenderPipelineDescriptor *descriptor, id<MTLRenderPipelineState> open);

void pass_end(void);
void pass_split_counter(void);

void bindings_create(void);
void draws_create(void);
void transfers_create(void);
void twod_create(void);

void reports_create(void);
id<MTLBuffer> report_results(void);
void report_reserve(void);
uint32_t report_slot(void);

void textures_create(void);
void textures_begin(void);

void present_create(CAMetalLayer *layer);
