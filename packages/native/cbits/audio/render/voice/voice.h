#pragma once

#include "audio/render/format.h"
#include "audio/signal/signal.h"

#define UNUSED_SPLITTER 0xFFFFFFFFu

enum sample_format {
    FORMAT_PCM16 = 2,
    FORMAT_FLOAT = 5,
    FORMAT_ADPCM = 6,
};

enum play_state {
    PLAY_STARTED = 0,
    PLAY_STOPPING = 1,
    PLAY_PAUSED = 2,
    PLAY_STOPPED = 3,
};

struct PACKED wave {
    uint64_t address;
    uint64_t size;
    int32_t start;
    int32_t end;
    uint8_t loop;
    uint8_t end_of_stream;
    uint8_t sent;
    uint8_t reserved;
    int32_t loop_count;
    uint64_t context_address;
    uint64_t context_size;
    int32_t loop_start;
    int32_t loop_end;
};

struct PACKED voice_head {
    uint32_t id;
    uint32_t node_id;
    uint8_t is_new;
    uint8_t in_use;
    uint8_t play_state;
    uint8_t format;
    uint32_t sample_rate;
    uint32_t reserved[2];
    uint32_t channel_count;
    float pitch;
    float volume;
};

struct PACKED voice_route {
    uint32_t wave_count;
    uint16_t wave_index;
    uint8_t reserved[6];
    uint64_t data_address;
    uint64_t data_size;
    uint32_t mix_id;
    uint32_t splitter_id;
};

struct PACKED voice_options {
    uint32_t channel_ids[CHANNELS];
    uint8_t reserved2;
    uint8_t flush_count;
    uint8_t reserved0[2];
    uint16_t decoding_flags;
    uint8_t quality;
    uint8_t reserved1[17];
};

struct voice_state {
    uint64_t played_samples;
    uint64_t fraction;
    uint32_t consumed_buffers;
    uint32_t index;
    int32_t offset;
    int32_t loop_count;
    float last_sample;
    int16_t adpcm[2];
    int16_t history[RESAMPLER_TAPS_HIGH];
    bool valid[WAVE_BUFFERS];
    struct filter filter;
};

struct voice {
    bool is_new;
    bool data_mapped;
    bool waves_mapped;
    enum play_state play_state;
    enum play_state previous_play_state;
    float previous_volume;
    uint32_t flush_count;
    struct voice_head head;
    struct voice_route route;
    struct voice_options options;
    struct biquad biquads[BIQUADS];
    struct wave waves[WAVE_BUFFERS];
};

void durian_voice_render(
    struct durian_renderer *renderer, struct voice *voice);

struct voice_state *durian_voice_state(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index);

void durian_state_advance(struct voice_state *state);

void durian_voice_load(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index);

void durian_voice_send(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index, const float *in, float fading);
