#pragma once

#include "audio/render/effect/echo/network.h"
#include "audio/render/effect/line.h"
#include "audio/render/effect/parameter.h"
#include "audio/render/mix/mix.h"

enum effect_type {
    EFFECT_NONE = 0,
    EFFECT_BUFFER_MIX = 1,
    EFFECT_AUX = 2,
    EFFECT_DELAY = 3,
    EFFECT_REVERB = 4,
    EFFECT_FIELD = 5,
    EFFECT_BIQUAD = 6,
    EFFECT_LIMITER = 7,
    EFFECT_CAPTURE = 8,
    EFFECT_COMPRESSOR = 9,
};

enum effect_status {
    STATUS_INITIALIZE = 0,
    STATUS_CHANGED = 1,
    STATUS_CURRENT = 2,
};

struct delay_state {
    struct line lines[CHANNELS];
    float low_pass[CHANNELS];
    float feedback[CHANNELS][CHANNELS];
    float in_gain;
    float out_gain;
    float dry_gain;
    float low_pass_gain;
    float low_pass_feedback;
};

struct limiter_state {
    struct line lines[CHANNELS];
    float detector[CHANNELS];
    float gain[CHANNELS];
};

struct compressor_state {
    float mean;
    float gain;
    float target;
    float coefficient;
};

struct effect {
    struct effect_input input;
    bool is_new;
    bool mapped;
    uint8_t status;
    float *memory;
    union {
        struct biquad_state biquads[CHANNELS];
        struct delay_state delay;
        struct network network;
        struct limiter_state limiter;
        struct compressor_state compressor;
    } state;
    union {
        uint8_t bytes[EFFECT_RESULT_SIZE];
        struct limiter_result limiter;
        struct compressor_result compressor;
    } result;
};

void durian_effect_render(struct durian_renderer *renderer,
    struct effect *effect, const struct mix *mix);

uint64_t durian_ring_size(const struct ring_parameter *parameter);

void durian_effect_bypass(const struct routing *routing);

void durian_aux_render(struct effect *effect, const struct routing *routing);

void durian_capture_render(
    struct effect *effect, const struct routing *routing);

void durian_biquad_render(
    struct effect *effect, const struct routing *routing);

void durian_delay_render(struct effect *effect, const struct routing *routing);

void durian_reverb_render(
    struct effect *effect, const struct routing *routing);

void durian_field_render(struct effect *effect, const struct routing *routing);

void durian_limiter_render(
    struct effect *effect, const struct routing *routing);

void durian_compressor_render(
    struct effect *effect, const struct routing *routing);
