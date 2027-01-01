#include "audio/render/effect/effect.h"

void durian_biquad_render(struct effect *effect, const struct routing *routing)
{
    struct biquad biquad;
    if (routing->revision >= FLOAT_BIQUAD_REVISION) {
        memcpy(biquad.coefficients, effect->input.biquad_float.coefficients,
            sizeof(biquad.coefficients));
    } else {
        biquad =
            durian_biquad_fixed(true, effect->input.biquad_fixed.coefficients);
    }
    if (effect->status == STATUS_INITIALIZE
        || (effect->status == STATUS_CHANGED
            && routing->revision < BIQUAD_RESET_REVISION)) {
        memset(effect->state.biquads, 0, sizeof(effect->state.biquads));
    }
    for (uint32_t i = 0; effect->input.enabled && i < routing->channels; i++) {
        durian_buffer_biquad(&biquad, &effect->state.biquads[i],
            routing->in[i], routing->out[i], routing->count);
    }
}
