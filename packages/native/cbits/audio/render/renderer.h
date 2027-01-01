#pragma once

#include <malloc/malloc.h>
#include <os/lock.h>

#include "audio/render/effect/effect.h"
#include "audio/render/mix/mix.h"
#include "audio/render/performance.h"
#include "audio/render/sink.h"
#include "audio/render/voice/voice.h"
#include "durian/audio/sound.h"

enum { DECODED_MAX = 0x3F00 };

struct pool {
    uint64_t address;
    uint64_t size;
};

struct durian_renderer {
    malloc_zone_t *zone;
    struct durian_stream *stream;
    struct object *event;
    os_unfair_lock lock;
    bool active;
    uint32_t revision;
    uint32_t user_revision;
    uint32_t sample_rate;
    uint32_t sample_count;
    uint32_t mix_buffer_count;
    uint32_t voice_count;
    uint32_t mix_count;
    uint32_t sink_count;
    uint32_t effect_count;
    uint32_t pool_count;
    uint32_t splitter_count;
    uint32_t destination_count;
    uint64_t elapsed_frames;
    struct pool *pools;
    struct voice *voices;
    struct levels *channels;
    struct voice_state *states;
    struct effect *effects;
    struct mix *mixes;
    struct sink *sinks;
    uint32_t *splitters;
    struct destination *destinations;
    uint32_t *mix_order;
    uint32_t *mix_inputs;
    uint32_t *effect_order;
    uint32_t mix_order_count;
    float *buffers;
    float *depop;
    struct performance performance;
    struct resampler resampler;
    float upsampler[UPSAMPLER_PHASES][UPSAMPLER_HISTORY];
    int16_t decoded[DECODED_MAX + 16];
    float voice_buffer[FRAME];
    float scratch[FRAME];
    int16_t samples[FRAME * SAMPLE_CHANNELS];
};

struct durian_renderer *durian_renderer_create(const void *data);

void durian_renderer_destroy(struct durian_renderer *renderer);

void durian_renderer_render(struct durian_renderer *renderer);
