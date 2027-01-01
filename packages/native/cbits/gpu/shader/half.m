#include <assert.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "gpu/draw/state.h"
#include "gpu/hash.h"
#import "gpu/metal/metal.h"
#import "gpu/shader/half.h"

#define HALF_TABLE 0x10000
#define HOLD_TIME  2000000000ll
#define LONG_CODE  0x4000
#define PIXEL_TYPE 2
#define INPUTS     0x18
#define INPUTS_END 0x38

const struct durian_shader_environment half_environment = {
    .depth_range = 1,
    .texture_slot = 2,
    .alpha_test = DURIAN_SHADER_UNUSED,
    .clip_distances = 0xff,
};

static struct {
    pthread_mutex_t lock;
    struct half *_Atomic table[HALF_TABLE];
    uint32_t count;
    struct translation *translated;
    __strong dispatch_group_t pending;
    _Atomic dispatch_time_t deadline;
} halves = {.lock = PTHREAD_MUTEX_INITIALIZER};

void halves_create(void)
{
    halves.pending = dispatch_group_create();
}

void durian_shader_settle(void)
{
    if (durian_gpu_has_shown()) {
        dispatch_group_wait(halves.pending, atomic_load(&halves.deadline));
    }
}

static void leave_open(MTL4RenderPipelineColorAttachmentDescriptor *color)
{
    color.pixelFormat = MTLPixelFormatUnspecialized;
    color.writeMask = MTLColorWriteMaskUnspecialized;
    color.blendingState = MTL4BlendStateUnspecialized;
    color.rgbBlendOperation = MTLBlendOperationUnspecialized;
    color.alphaBlendOperation = MTLBlendOperationUnspecialized;
    color.sourceRGBBlendFactor = MTLBlendFactorUnspecialized;
    color.destinationRGBBlendFactor = MTLBlendFactorUnspecialized;
    color.sourceAlphaBlendFactor = MTLBlendFactorUnspecialized;
    color.destinationAlphaBlendFactor = MTLBlendFactorUnspecialized;
}

MTL4RenderPipelineDescriptor *half_descriptor(
    MTL4FunctionDescriptor *vertex, MTL4FunctionDescriptor *pixel)
{
    MTL4RenderPipelineDescriptor *descriptor =
        [MTL4RenderPipelineDescriptor new];
    descriptor.vertexFunctionDescriptor =
        vertex ?: metal_function(metal.library, @"partner_vertex");
    descriptor.fragmentFunctionDescriptor =
        pixel ?: metal_function(metal.library, @"partner_fragment");
    for (uint32_t i = 0; i < TARGET_COUNT; i++) {
        leave_open(descriptor.colorAttachments[i]);
    }

    return descriptor;
}

static void build_shortest(void)
{
    pthread_mutex_lock(&halves.lock);
    struct half *half = (struct half *) halves.translated;
    halves.translated = half->translation.next;
    pthread_mutex_unlock(&halves.lock);

    id<MTLLibrary> library = half->translation.library;
    bool pixel = half->translation.functions[ROLE_FRAGMENT];
    half->state = metal_pipeline(pixel
            ? half_descriptor(nil, metal_function(library, @"fragment_main"))
            : half_descriptor(metal_function(library, @"vertex_main"), nil),
        nil);
    atomic_store(&half->ready, half->state != nil);
    dispatch_group_leave(halves.pending);
}

static void translated(struct translation *translation)
{
    free((void *) translation->request.stages[0]);
    if (!translation->library) {
        dispatch_group_leave(halves.pending);
        return;
    }

    pthread_mutex_lock(&halves.lock);
    translate_place(&halves.translated, translation);
    pthread_mutex_unlock(&halves.lock);
    metal_schedule([NSBlockOperation blockOperationWithBlock:^{
        build_shortest();
    }],
        URGENCY_AHEAD);
}

static struct half *_Atomic *slot_of(uint64_t hash, uint32_t size)
{
    uint32_t index = (uint32_t) hash % HALF_TABLE;
    struct half *half;
    while ((half = atomic_load(&halves.table[index]))
        && (half->hash != hash || half->size != size)) {
        index = (index + 1) % HALF_TABLE;
    }

    return &halves.table[index];
}

static uint32_t turn_of(const uint8_t *code, uint32_t size)
{
    if (size > LONG_CODE) {
        return 0;
    }

    uint32_t inputs = 0;
    for (uint32_t i = INPUTS; i < INPUTS_END; i++) {
        inputs += code[i] != 0;
    }
    bool simple = (code[0] & 0x1f) == PIXEL_TYPE && inputs < 2;
    return simple ? size : LONG_CODE + size;
}

static struct half *create(const uint8_t *code, uint32_t size, uint64_t hash)
{
    struct half *half = calloc(1, sizeof(*half));
    uint8_t *copy = malloc(size);
    assert(half && copy && "failed to keep a half");
    memcpy(copy, code, size);
    half->hash = hash;
    half->size = size;

    struct durian_shader_request *request = &half->translation.request;
    request->stages[0] = copy;
    request->sizes[0] = size;
    request->environment = half_environment;
    request->environment.kind = DURIAN_SHADER_HALF;
    half->translation.finished = translated;
    half->translation.turn = turn_of(code, size);
    return half;
}

static struct half *find(const uint8_t *code, uint32_t size, uint64_t hash)
{
    pthread_mutex_lock(&halves.lock);
    struct half *_Atomic *slot = slot_of(hash, size);
    if (!atomic_load(slot)) {
        assert(halves.count++ < HALF_TABLE / 2 && "too many shader halves");
        struct half *half = create(code, size, hash);
        atomic_store(slot, half);
        if (!dispatch_group_wait(halves.pending, DISPATCH_TIME_NOW)) {
            atomic_store(
                &halves.deadline, dispatch_time(DISPATCH_TIME_NOW, HOLD_TIME));
        }
        dispatch_group_enter(halves.pending);
        translate_later(&half->translation, true);
    }
    struct half *half = atomic_load(slot);
    pthread_mutex_unlock(&halves.lock);
    return half;
}

void half_prepare(const uint8_t *code, uint32_t size)
{
    find(code, size, hash_bytes(code, size, 0));
}

static void move_forward(struct half *half)
{
    struct translation *translation = &half->translation;
    pthread_mutex_lock(&halves.lock);
    struct translation **at = &halves.translated;
    while (*at && *at != translation) {
        at = &(*at)->next;
    }
    if (*at) {
        *at = translation->next;
        translation->turn = translation->functions[ROLE_FRAGMENT] ? 0 : 1;
        translate_place(&halves.translated, translation);
    }
    pthread_mutex_unlock(&halves.lock);
}

struct half *half_take(const struct program *program)
{
    struct half *half = find(program->code, program->size, program->hash);
    translate_wait(&half->translation);
    if (!atomic_load(&half->ready)) {
        move_forward(half);
    }
    return half;
}
