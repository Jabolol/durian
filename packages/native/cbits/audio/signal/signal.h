#pragma once

#include <stdbool.h>
#include <stdint.h>

enum {
    BIQUADS = 2,
    COEFFICIENTS = 5,
    UPSAMPLER_PHASES = 3,
    UPSAMPLER_HISTORY = 20,
    UPSAMPLER_INPUT = 160,
    UPSAMPLER_OUTPUT = 240,
};

struct biquad {
    uint8_t enabled;
    uint8_t reserved[3];
    float coefficients[COEFFICIENTS];
};

struct biquad_state {
    float s0;
    float s1;
};

struct filter {
    struct biquad_state states[BIQUADS];
    bool running[BIQUADS];
};

enum {
    ADPCM_FRAME_BYTES = 8,
    ADPCM_FRAME_SAMPLES = 14,
    ADPCM_COEFFICIENTS = 16,
};

enum {
    RESAMPLER_PHASES = 128,
    RESAMPLER_CURVES = 3,
    RESAMPLER_TAPS = 4,
    RESAMPLER_TAPS_HIGH = 8,
};

enum resampler_quality {
    QUALITY_HIGH = 1,
    QUALITY_LOW = 2,
};

struct resampler {
    int16_t normal[RESAMPLER_CURVES][RESAMPLER_PHASES][RESAMPLER_TAPS];
    int16_t high[RESAMPLER_CURVES][RESAMPLER_PHASES][RESAMPLER_TAPS_HIGH];
};

void durian_adpcm_decode(const uint8_t *frame, const int16_t *coefficients,
    uint32_t first, int16_t history[2], int16_t *out, uint32_t count);

void durian_resampler_create(struct resampler *resampler);

void durian_resampler_run(const struct resampler *resampler, uint8_t quality,
    const int16_t *in, uint64_t step, uint64_t position, float *out,
    uint32_t count);

struct biquad durian_biquad_fixed(
    uint8_t enabled, const int16_t coefficients[COEFFICIENTS]);

void durian_buffer_biquad(const struct biquad *biquad,
    struct biquad_state *state, const float *in, float *out, uint32_t count);

const float *durian_filter_run(struct filter *filter,
    const struct biquad biquads[BIQUADS], const float *in, float *out,
    uint32_t count);

void durian_buffer_add(
    float *out, const float *in, float volume, uint32_t count);

void durian_buffer_add_ramp(
    float *out, const float *in, float from, float to, uint32_t count);

void durian_buffer_scale(float *buffer, float from, float to, uint32_t count);

void durian_buffer_decay(
    float *buffer, float *level, float factor, uint32_t count);

void durian_buffer_store(const float *in, int16_t *out, uint32_t count);

void durian_buffer_interleave(
    const float *left, const float *right, int16_t *out, uint32_t count);

void durian_upsampler_create(float taps[UPSAMPLER_PHASES][UPSAMPLER_HISTORY]);

void durian_buffer_upsample(
    const float taps[UPSAMPLER_PHASES][UPSAMPLER_HISTORY],
    float history[UPSAMPLER_HISTORY], const float *in, float *out);
