#include "audio/render/effect/effect.h"
#include "audio/render/effect/unit.h"

enum { LOW_FREQUENCY = 3 };

static const uint8_t links[CHANNELS + 1][CHANNELS] = {
    [2] = {0b10, 0b01},
    [4] = {0b0110, 0b1001, 0b1001, 0b0110},
    [6] = {0b010100, 0b100100, 0b000011, 0, 0b100001, 0b010010},
};

static void create(struct effect *effect, uint32_t channels)
{
    const struct delay_parameter *parameter = &effect->input.delay;
    struct delay_state *state = &effect->state.delay;
    float *memory = effect->memory;
    float length =
        fixed_rate(parameter->sample_rate) * (float) parameter->delay_max;
    float limit = EFFECT_MEMORY / (float) channels;
    *state = (struct delay_state) {0};
    for (uint32_t i = 0; i < channels; i++) {
        state->lines[i] = durian_line_create(&memory, fminf(length, limit));
    }
}

static void update_feedback(float feedback[CHANNELS][CHANNELS],
    uint32_t channels, float gain, float spread)
{
    float cross = spread * gain * (channels > 2 ? 0.5f : 1);
    for (uint32_t i = 0; i < channels; i++) {
        for (uint32_t j = 0; j < channels; j++) {
            feedback[i][j] = links[channels][i] >> j & 1 ? cross : 0;
        }
        feedback[i][i] = (1 - spread) * gain;
    }
    if (channels == CHANNELS) {
        feedback[LOW_FREQUENCY][LOW_FREQUENCY] = gain;
    }
}

static void update(struct delay_state *state,
    const struct delay_parameter *parameter, uint32_t channels)
{
    float length =
        fixed_rate(parameter->sample_rate) * (float) parameter->delay;
    for (uint32_t i = 0; i < channels; i++) {
        durian_line_resize(&state->lines[i], length);
    }
    update_feedback(state->feedback, channels,
        fixed(parameter->feedback_gain) * 0.98f, fixed(parameter->spread));
    state->in_gain = fixed(parameter->in_gain);
    state->out_gain = fixed(parameter->out_gain);
    state->dry_gain = fixed(parameter->dry_gain);
    state->low_pass_feedback = 0.95f * fixed(parameter->low_pass);
    state->low_pass_gain = 1 - state->low_pass_feedback;
}

static inline void run_sample(struct delay_state *state,
    const struct routing *routing, uint32_t channels, uint32_t sample)
{
    float delayed[CHANNELS];
    float dry[CHANNELS];
    for (uint32_t i = 0; i < channels; i++) {
        delayed[i] = line_oldest(&state->lines[i]);
        dry[i] = routing->in[i][sample];
    }
    for (uint32_t i = 0; i < channels; i++) {
        float sum = dry[i] * state->in_gain;
        for (uint32_t j = 0; j < channels; j++) {
            sum += delayed[j] * state->feedback[i][j];
        }
        state->low_pass[i] = state->low_pass[i] * state->low_pass_feedback
            + sum * state->low_pass_gain;
        line_push(&state->lines[i], state->low_pass[i]);
        routing->out[i][sample] =
            dry[i] * state->dry_gain + delayed[i] * state->out_gain;
    }
}

void durian_delay_render(struct effect *effect, const struct routing *routing)
{
    struct delay_state *state = &effect->state.delay;
    uint32_t channels = routing->channels;
    if (effect->status == STATUS_INITIALIZE) {
        create(effect, channels);
    }
    if (effect->status != STATUS_CURRENT) {
        update(state, &effect->input.delay, channels);
    }
    for (uint32_t i = 0; effect->input.enabled && i < routing->count; i++) {
        run_sample(state, routing, channels, i);
    }
}
