#include "audio/render/renderer.h"

static bool is_wide(uint8_t type)
{
    return type == EFFECT_BUFFER_MIX || type == EFFECT_AUX
        || type == EFFECT_CAPTURE;
}

static uint32_t channels_of(
    const struct effect_input *input, uint32_t revision)
{
    uint32_t count = input->ports.channel_count;
    uint32_t limit = is_wide(input->type) ? MIX_VOLUMES : CHANNELS;
    switch (input->type) {
        case EFFECT_BUFFER_MIX: count = input->buffer_mix.count; break;
        case EFFECT_AUX:
        case EFFECT_CAPTURE: count = input->ring.channel_count; break;
        case EFFECT_BIQUAD:
            count = revision >= FLOAT_BIQUAD_REVISION
                ? input->biquad_float.channel_count
                : input->biquad_fixed.channel_count;
            break;
        default:
            limit = count == 1 || count == 2 || count == 4 || count == 6
                ? count
                : 0;
    }
    return count < limit ? count : limit;
}

static struct routing route(struct durian_renderer *renderer,
    const struct effect_input *input, const struct mix *mix)
{
    static const uint8_t old_order[CHANNELS] = {0, 1, 4, 5, 2, 3};
    const uint8_t *inputs = input->bytes;
    const uint8_t *outputs =
        inputs + (is_wide(input->type) ? MIX_VOLUMES : CHANNELS);
    struct routing routing = {
        .channels = channels_of(input, renderer->revision),
        .count = renderer->sample_count,
        .revision = renderer->revision,
    };
    bool reorder = renderer->revision < CHANNEL_ORDER_REVISION
        && input->type >= EFFECT_DELAY && input->type <= EFFECT_FIELD
        && routing.channels == CHANNELS;
    for (uint32_t i = 0; i < routing.channels; i++) {
        uint32_t port = reorder ? old_order[i] : i;
        routing.in[i] = durian_mix_buffer(renderer, mix, inputs[port]);
        routing.out[i] = durian_mix_buffer(renderer, mix, outputs[port]);
    }
    return routing;
}

void durian_effect_bypass(const struct routing *routing)
{
    for (uint32_t i = 0; i < routing->channels; i++) {
        memmove(
            routing->out[i], routing->in[i], routing->count * sizeof(float));
    }
}

static void mix_buffers(
    const struct effect *effect, const struct routing *routing)
{
    for (uint32_t i = 0; effect->input.enabled && i < routing->channels; i++) {
        float volume = effect->input.buffer_mix.volumes[i];
        if (volume != 0) {
            durian_buffer_add(
                routing->out[i], routing->in[i], volume, routing->count);
        }
    }
}

void durian_effect_render(struct durian_renderer *renderer,
    struct effect *effect, const struct mix *mix)
{
    struct routing routing = route(renderer, &effect->input, mix);
    uint8_t type = effect->input.type;
    if (!effect->input.enabled && !is_wide(type)) {
        durian_effect_bypass(&routing);
    }
    if (!routing.channels && !is_wide(type) && type != EFFECT_BIQUAD) {
        type = EFFECT_NONE;
    }
    switch (type) {
        case EFFECT_BUFFER_MIX: mix_buffers(effect, &routing); break;
        case EFFECT_AUX: durian_aux_render(effect, &routing); break;
        case EFFECT_DELAY: durian_delay_render(effect, &routing); break;
        case EFFECT_REVERB: durian_reverb_render(effect, &routing); break;
        case EFFECT_FIELD: durian_field_render(effect, &routing); break;
        case EFFECT_BIQUAD: durian_biquad_render(effect, &routing); break;
        case EFFECT_LIMITER: durian_limiter_render(effect, &routing); break;
        case EFFECT_CAPTURE: durian_capture_render(effect, &routing); break;
        case EFFECT_COMPRESSOR:
            durian_compressor_render(effect, &routing);
            break;
    }
    effect->is_new = false;
    effect->status = STATUS_CURRENT;
}
