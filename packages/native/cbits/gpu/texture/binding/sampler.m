#include <assert.h>
#include <string.h>

#include "gpu/cache.h"
#import "gpu/texture/binding/header.h"

#define SAMPLER_LIMIT 0x1000
#define FILTER_LINEAR 2

struct sampler {
    struct words words;
    uint64_t epoch;
    MTLResourceID identity;
};

static struct {
    struct sampler all[SAMPLER_LIMIT];
    uint64_t pool;
    struct cache states;
} samplers;

static MTLSamplerBorderColor border_color(const uint32_t *words)
{
    float color[4];
    memcpy(color, words + 4, sizeof(color));
    if (color[3] < 0.5f) {
        return MTLSamplerBorderColorTransparentBlack;
    }

    return color[0] + color[1] + color[2] > 1.5f
        ? MTLSamplerBorderColorOpaqueWhite
        : MTLSamplerBorderColorOpaqueBlack;
}

static id<MTLSamplerState> create(const uint32_t *words)
{
    static const uint8_t modes[8] = {MTLSamplerAddressModeRepeat,
        MTLSamplerAddressModeMirrorRepeat, MTLSamplerAddressModeClampToEdge,
        MTLSamplerAddressModeClampToBorderColor,
        MTLSamplerAddressModeClampToBorderColor,
        MTLSamplerAddressModeMirrorClampToEdge,
        MTLSamplerAddressModeMirrorClampToEdge,
        MTLSamplerAddressModeMirrorClampToEdge};
    static const uint8_t anisotropy[8] = {1, 2, 4, 6, 8, 10, 12, 16};
    MTLSamplerDescriptor *sampler = [MTLSamplerDescriptor new];
    sampler.supportArgumentBuffers = YES;
    sampler.sAddressMode = modes[bits(words[0], 0, 3)];
    sampler.tAddressMode = modes[bits(words[0], 3, 3)];
    sampler.rAddressMode = modes[bits(words[0], 6, 3)];
    if (bits(words[0], 9, 1)) {
        sampler.compareFunction = (MTLCompareFunction) bits(words[0], 10, 3);
    }
    sampler.magFilter = bits(words[1], 0, 2) == FILTER_LINEAR;
    sampler.minFilter = bits(words[1], 4, 2) == FILTER_LINEAR;
    sampler.mipFilter =
        (MTLSamplerMipFilter) (larger(bits(words[1], 6, 2), 1) - 1);
    sampler.maxAnisotropy = anisotropy[bits(words[0], 20, 3)];
    sampler.lodMinClamp = (float) bits(words[2], 0, 12) / 256.0f;
    sampler.lodMaxClamp = (float) bits(words[2], 12, 12) / 256.0f;
    sampler.lodBias = (float) ((int32_t) (words[1] << 7) >> 19) / 256.0f;
    sampler.borderColor = border_color(words);
    id<MTLSamplerState> state =
        [metal.device newSamplerStateWithDescriptor:sampler];
    assert(state && "failed to create a sampler");
    return state;
}

MTLResourceID sampler_at(uint64_t pool, uint32_t index)
{
    struct sampler *sampler = &samplers.all[index % SAMPLER_LIMIT];
    metal.epoch += pool != samplers.pool;
    samplers.pool = pool;
    if (sampler->epoch == metal.epoch) {
        return sampler->identity;
    }

    if (words_read(&sampler->words, pool, index) || !sampler->epoch) {
        __strong id *state = cache_slot(
            &samplers.states, &sampler->words, sizeof(sampler->words));
        *state = *state ? *state : create(sampler->words.at);
        sampler->identity = [*state gpuResourceID];
    }
    sampler->epoch = metal.epoch;
    return sampler->identity;
}
