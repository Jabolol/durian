#include <math.h>

#include "audio/render/effect/effect.h"

static void create(struct effect *effect)
{
    struct limiter_state *state = &effect->state.limiter;
    float *memory = effect->memory;
    float length = fminf((float) effect->input.limiter.delay_samples_max,
        EFFECT_MEMORY / (float) CHANNELS);
    *state = (struct limiter_state) {0};
    for (uint32_t i = 0; i < CHANNELS; i++) {
        state->lines[i] = durian_line_create(&memory, length);
        state->gain[i] = 1;
    }
}

static void run_channel(struct effect *effect, uint32_t channel,
    const float *in, float *out, uint32_t count)
{
    const struct limiter_parameter *parameter = &effect->input.limiter;
    struct limiter_state *state = &effect->state.limiter;
    struct limiter_result *result = &effect->result.limiter;
    float detector = state->detector[channel];
    float gain = state->gain[channel];
    float peak = result->input_peak[channel];
    float lowest = result->gain_minimum[channel];
    for (uint32_t s = 0; s < count; s++) {
        float sample = in[s] * parameter->in_gain;
        float level = fabsf(sample) / 32768;
        detector += (level > detector ? parameter->attack : parameter->release)
            * (level - detector);
        float target = detector > parameter->threshold
            ? parameter->threshold / detector
            : 1;
        gain += (gain > target ? parameter->attack : parameter->release)
            * (target - gain);
        out[s] = line_swap(&state->lines[channel], sample) * gain
            * parameter->out_gain;
        peak = fmaxf(peak, level);
        lowest = fminf(lowest, gain);
    }
    state->detector[channel] = detector;
    state->gain[channel] = gain;
    result->input_peak[channel] = peak;
    result->gain_minimum[channel] = lowest;
}

void durian_limiter_render(
    struct effect *effect, const struct routing *routing)
{
    const struct limiter_parameter *parameter = &effect->input.limiter;
    if (effect->status == STATUS_INITIALIZE) {
        create(effect);
    }
    if (effect->status == STATUS_INITIALIZE || parameter->statistics_reset) {
        for (uint32_t i = 0; i < CHANNELS; i++) {
            effect->result.limiter.input_peak[i] = 0;
            effect->result.limiter.gain_minimum[i] = 1;
        }
        effect->input.limiter.statistics_reset = false;
    }
    for (uint32_t i = 0; effect->input.enabled && i < routing->channels; i++) {
        durian_line_resize(
            &effect->state.limiter.lines[i], (float) parameter->delay_samples);
        run_channel(
            effect, i, routing->in[i], routing->out[i], routing->count);
    }
}
