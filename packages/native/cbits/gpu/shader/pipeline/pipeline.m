#import "gpu/shader/pipeline.h"

#include <assert.h>
#include <stdlib.h>
#include <string.h>

#include "gpu/command/maxwell.h"
#include "gpu/hash.h"
#import "gpu/shader/half.h"
#import "gpu/shader/script.h"

#define PIPELINE_TABLE 0x10000

static struct {
    void *table[PIPELINE_TABLE];
    uint32_t count;
} pipelines;

static struct pipeline_key key_of(const uint32_t *registers,
    const struct module *module, const struct shape *shape)
{
    struct pipeline_key key;
    memset(&key, 0, sizeof(key));
    key.module = module->id;
    key.samples = shape->samples;
    key.coverage = registers[THREED_MULTISAMPLE_CONTROL] & 1;
    for (uint32_t i = 0; i < TARGET_COUNT; i++) {
        key.colors[i] = (uint32_t) shape->colors[i];
        key.blends[i] = shape->colors[i] ? blend_pack(registers, i) : 0;
    }
    if (!module->paired) {
        vertex_describe(&key, registers,
            module->translation.functions[ROLE_VERTEX]->attributes);
    }

    return key;
}

static MTL4RenderPipelineDescriptor *descriptor_of(
    const struct pipeline_key *key, const struct module *module)
{
    id<MTLLibrary> library = module->translation.library;
    MTL4RenderPipelineDescriptor *descriptor =
        [MTL4RenderPipelineDescriptor new];
    descriptor.vertexFunctionDescriptor =
        metal_function(library, @"vertex_main");
    if (module->translation.functions[ROLE_FRAGMENT]) {
        descriptor.fragmentFunctionDescriptor =
            metal_function(library, @"fragment_main");
    }
    descriptor.vertexDescriptor = vertex_layout(key);
    descriptor.rasterSampleCount = key->samples;
    if (key->coverage) {
        descriptor.alphaToCoverageState = MTL4AlphaToCoverageStateEnabled;
    }

    return descriptor;
}

static MTL4RenderPipelineDescriptor *paired_descriptor(
    const struct module *module)
{
    const struct durian_shader_function *const *functions =
        module->translation.functions;
    return half_descriptor(module->vertex
            ? metal_function(module->vertex, @"vertex_main")
            : script_stage(functions[ROLE_VERTEX], 0),
        module->pixel ? metal_function(module->pixel, @"fragment_main")
                      : script_stage(functions[ROLE_FRAGMENT],
                            module->key.environment.targets[0]));
}

static bool paints(const struct module *module, uint32_t target)
{
    return !module->paired || module->pixel
        || module->translation.functions[ROLE_FRAGMENT]->targets >> target & 1;
}

static id<MTLRenderPipelineState> build(
    const struct pipeline_key *key, const struct module *module)
{
    if (module->paired && !module->open) {
        return nil;
    }

    MTL4RenderPipelineDescriptor *descriptor = module->paired
        ? paired_descriptor(module)
        : descriptor_of(key, module);
    for (uint32_t i = 0; i < TARGET_COUNT; i++) {
        [descriptor.colorAttachments[i] reset];
        if (key->colors[i]) {
            blend_apply(descriptor.colorAttachments[i],
                (MTLPixelFormat) key->colors[i],
                paints(module, i) ? key->blends[i] : 0);
        }
    }
    return metal_pipeline(descriptor, module->open);
}

static void start(struct pipeline *pipeline, struct module *module)
{
    pipeline->creation = [NSBlockOperation blockOperationWithBlock:^{
        pipeline->state = build(&pipeline->key, module);
        if (!pipeline->state) {
            gpu_report("module %u has no pipeline", module->id);
        }
        atomic_store_explicit(&pipeline->created, true, memory_order_release);
    }];
    if (module->paired && !module->opening) {
        module->opening = [NSBlockOperation blockOperationWithBlock: ^{
            module->open = metal_pipeline(paired_descriptor(module), nil);
        }];
        metal_schedule(module->opening, URGENCY_NOW);
    }
    if (module->opening) {
        [pipeline->creation addDependency:module->opening];
    }
    if (!module->joined) {
        metal_schedule(pipeline->creation, URGENCY_NOW);
    } else if (module->joined->vertex && module->joined->pixel) {
        metal_schedule(pipeline->creation, URGENCY_BEHIND);
    } else {
        pipeline->creation.queuePriority = NSOperationQueuePriorityHigh;
        metal_schedule(pipeline->creation, URGENCY_AHEAD);
    }
}

bool pipeline_created(const struct pipeline *pipeline)
{
    return atomic_load_explicit(&pipeline->created, memory_order_acquire);
}

id<MTLRenderPipelineState> pipeline_state(const struct pipeline *pipeline)
{
    if (!pipeline_created(pipeline)) {
        [pipeline->creation waitUntilFinished];
    }

    return pipeline->state;
}

struct pipeline *pipeline_find(const uint32_t *registers,
    struct module *module, const struct shape *shape)
{
    struct pipeline_key key = key_of(registers, module, shape);
    uint64_t hash = hash_bytes(&key, sizeof(key), 0);
    void **slot =
        hash_slot(pipelines.table, PIPELINE_TABLE, hash, &key, sizeof(key));
    if (*slot) {
        return *slot;
    }

    assert(pipelines.count++ < PIPELINE_TABLE / 2 && "too many pipelines");
    struct pipeline *pipeline = calloc(1, sizeof(*pipeline));
    assert(pipeline && "failed to keep a pipeline");
    pipeline->key = key;
    pipeline->hash = hash;
    for (uint32_t i = 0; i < ROLE_COUNT; i++) {
        const struct durian_shader_function *function =
            module->translation.functions[i];
        pipeline->constants[i] = function ? function->constant_count : 0;
    }
    @autoreleasepool {
        start(pipeline, module);
    }
    *slot = pipeline;
    return pipeline;
}
