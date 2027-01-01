#include "audio/signal/signal.h"

#include <arm_neon.h>
#include <math.h>
#include <string.h>

void durian_buffer_add(
    float *out, const float *in, float volume, uint32_t count)
{
    for (uint32_t i = 0; i < count; i++) {
        out[i] += in[i] * volume;
    }
}

void durian_buffer_add_ramp(
    float *out, const float *in, float from, float to, uint32_t count)
{
    if (from == to) {
        if (to != 0) {
            durian_buffer_add(out, in, to, count);
        }
        return;
    }
    float step = (to - from) / (float) count;
    for (uint32_t i = 0; i < count; i++) {
        out[i] += in[i] * (from + (float) i * step);
    }
}

void durian_buffer_scale(float *buffer, float from, float to, uint32_t count)
{
    if (from == 1 && to == 1) {
        return;
    }
    float step = (to - from) / (float) count;
    for (uint32_t i = 0; i < count; i++) {
        buffer[i] *= from + (float) i * step;
    }
}

void durian_buffer_decay(
    float *buffer, float *level, float factor, uint32_t count)
{
    float value = *level;
    if (value == 0) {
        return;
    }
    for (uint32_t i = 0; i < count; i++) {
        value *= factor;
        buffer[i] += value;
    }
    *level = fabsf(value) < 0.5f ? 0 : value;
}

static inline int16x8_t saturate(const float *in)
{
    int32x4_t low = vcvtnq_s32_f32(vld1q_f32(in));
    int32x4_t high = vcvtnq_s32_f32(vld1q_f32(in + 4));
    return vqmovn_high_s32(vqmovn_s32(low), high);
}

void durian_buffer_store(const float *in, int16_t *out, uint32_t count)
{
    for (uint32_t i = 0; i < count; i += 8) {
        vst1q_s16(out + i, saturate(in + i));
    }
}

void durian_buffer_interleave(
    const float *left, const float *right, int16_t *out, uint32_t count)
{
    for (uint32_t i = 0; i < count; i += 8) {
        int16x8x2_t pair = {{saturate(left + i), saturate(right + i)}};
        vst2q_s16(out + i * 2, pair);
    }
}

static float kernel(float distance)
{
    if (distance == 0) {
        return 1;
    }
    float angle = (float) M_PI * distance;
    float turn = 2 * (float) M_PI * (distance / UPSAMPLER_HISTORY + 0.5f);
    float window = 0.41f - 0.5f * cosf(turn) + 0.09f * cosf(2 * turn);
    return sinf(angle) / angle * window;
}

static float interpolate(const float samples[UPSAMPLER_HISTORY],
    const float taps[UPSAMPLER_HISTORY])
{
    float32x4_t sum = vdupq_n_f32(0);
    for (uint32_t i = 0; i < UPSAMPLER_HISTORY; i += 4) {
        sum = vfmaq_f32(sum, vld1q_f32(samples + i), vld1q_f32(taps + i));
    }
    return vaddvq_f32(sum);
}

void durian_upsampler_create(float taps[UPSAMPLER_PHASES][UPSAMPLER_HISTORY])
{
    for (uint32_t phase = 0; phase < UPSAMPLER_PHASES; phase++) {
        float center = 9 + (float) phase / UPSAMPLER_PHASES;
        for (uint32_t i = 0; i < UPSAMPLER_HISTORY; i++) {
            taps[phase][i] = kernel((float) i - center);
        }
    }
}

void durian_buffer_upsample(
    const float taps[UPSAMPLER_PHASES][UPSAMPLER_HISTORY],
    float history[UPSAMPLER_HISTORY], const float *in, float *out)
{
    float samples[UPSAMPLER_HISTORY + UPSAMPLER_INPUT];
    memcpy(samples, history, UPSAMPLER_HISTORY * sizeof(float));
    memcpy(samples + UPSAMPLER_HISTORY, in, UPSAMPLER_INPUT * sizeof(float));
    for (uint32_t i = 0; i < UPSAMPLER_OUTPUT; i++) {
        uint32_t position =
            i * UPSAMPLER_PHASES * UPSAMPLER_INPUT / UPSAMPLER_OUTPUT;
        out[i] = interpolate(samples + 1 + position / UPSAMPLER_PHASES,
            taps[position % UPSAMPLER_PHASES]);
    }
    memcpy(
        history, samples + UPSAMPLER_INPUT, UPSAMPLER_HISTORY * sizeof(float));
}
