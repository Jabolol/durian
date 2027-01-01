#include <math.h>

#include "audio/render/effect/effect.h"

enum { KNEE = 3 };

static float target_gain(
    const struct compressor_parameter *parameter, float mean)
{
    float level = mean < 1e-10f ? -100 : 10 * log10f(mean);
    float over = level - parameter->threshold;
    float slope = 1 / parameter->ratio - 1;
    if (over < -KNEE / 2.0f) {
        return 1;
    }
    if (over >= KNEE / 2.0f) {
        return powf(10, slope * over / 20);
    }
    float inside = over + KNEE / 2.0f;
    return powf(10, slope * inside * inside / (2 * KNEE) / 20);
}

static float output_gain(const struct compressor_parameter *parameter)
{
    float makeup = parameter->makeup_enabled
        ? parameter->threshold * 0.5f * (1 / parameter->ratio - 1) - 3
        : 0;
    return powf(10, (parameter->out_gain + makeup) / 20);
}

static void follow(struct compressor_state *state,
    const struct compressor_parameter *parameter, float target)
{
    float drop = state->target - target;
    if (drop > 0.08f) {
        state->coefficient = parameter->attack;
        state->target = target;
    } else if (drop < -0.08f) {
        state->coefficient = parameter->release;
        state->target = target;
    } else if (fabsf(state->gain - target) < 0.001f) {
        state->target = target;
    }
    state->gain += state->coefficient * (target - state->gain);
}

static void run(struct effect *effect, const struct routing *routing)
{
    const struct compressor_parameter *parameter = &effect->input.compressor;
    struct compressor_state *state = &effect->state.compressor;
    struct compressor_result *result = &effect->result.compressor;
    uint32_t channels = routing->channels;
    float out_gain = output_gain(parameter);
    for (uint32_t s = 0; s < routing->count; s++) {
        float energy = 0;
        for (uint32_t i = 0; i < channels; i++) {
            float sample = routing->in[i][s] / 32768;
            energy += sample * sample;
        }
        float mean = energy / (float) channels;
        state->mean += parameter->detector * (mean - state->mean);
        follow(state, parameter, target_gain(parameter, state->mean));
        float gain = state->gain * out_gain;
        for (uint32_t i = 0; i < channels; i++) {
            routing->out[i][s] = routing->in[i][s] * gain;
        }
        result->mean_maximum = fmaxf(result->mean_maximum, mean);
        result->gain_minimum = fminf(result->gain_minimum, gain);
    }
}

void durian_compressor_render(
    struct effect *effect, const struct routing *routing)
{
    struct compressor_parameter *parameter = &effect->input.compressor;
    struct compressor_result *result = &effect->result.compressor;
    if (effect->status == STATUS_INITIALIZE) {
        effect->state.compressor = (struct compressor_state) {
            .gain = 1, .target = 1, .coefficient = parameter->release};
    }
    if (effect->status == STATUS_INITIALIZE || parameter->statistics_reset) {
        *result = (struct compressor_result) {.gain_minimum = 1};
        parameter->statistics_reset = false;
    }
    if (!effect->input.enabled) {
        return;
    }
    for (uint32_t i = 0; i < routing->channels; i++) {
        result->last_samples[i] =
            fabsf(routing->in[i][routing->count - 1]) / 32768;
    }
    run(effect, routing);
}
