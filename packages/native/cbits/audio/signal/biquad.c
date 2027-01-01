#include <string.h>

#include "audio/signal/signal.h"

struct biquad durian_biquad_fixed(
    uint8_t enabled, const int16_t coefficients[COEFFICIENTS])
{
    struct biquad biquad = {.enabled = enabled};
    for (uint32_t i = 0; i < COEFFICIENTS; i++) {
        biquad.coefficients[i] = (float) coefficients[i] / 16384;
    }
    return biquad;
}

static inline __attribute__((always_inline)) void run(uint32_t stages,
    const struct biquad *biquads, struct biquad_state *states, const float *in,
    float *out, uint32_t count)
{
    struct biquad local[BIQUADS];
    struct biquad_state running[BIQUADS];
    memcpy(local, biquads, stages * sizeof(local[0]));
    memcpy(running, states, stages * sizeof(running[0]));
    for (uint32_t i = 0; i < count; i++) {
        float sample = in[i];
        for (uint32_t j = 0; j < stages; j++) {
            const float *factors = local[j].coefficients;
            struct biquad_state *state = &running[j];
            float next = sample * factors[0] + state->s0;
            state->s0 = sample * factors[1] + state->s1 + next * factors[3];
            state->s1 = sample * factors[2] + next * factors[4];
            sample = next;
        }
        out[i] = sample;
    }
    memcpy(states, running, stages * sizeof(running[0]));
}

void durian_buffer_biquad(const struct biquad *biquad,
    struct biquad_state *state, const float *in, float *out, uint32_t count)
{
    run(1, biquad, state, in, out, count);
}

const float *durian_filter_run(struct filter *filter,
    const struct biquad biquads[BIQUADS], const float *in, float *out,
    uint32_t count)
{
    for (uint32_t i = 0; i < BIQUADS; i++) {
        if (!filter->running[i]) {
            filter->states[i] = (struct biquad_state) {0};
        }
        filter->running[i] = biquads[i].enabled;
    }
    if (biquads[0].enabled && biquads[1].enabled) {
        run(BIQUADS, biquads, filter->states, in, out, count);
        return out;
    }
    for (uint32_t i = 0; i < BIQUADS; i++) {
        if (biquads[i].enabled) {
            run(1, &biquads[i], &filter->states[i], in, out, count);
            return out;
        }
    }
    return in;
}
