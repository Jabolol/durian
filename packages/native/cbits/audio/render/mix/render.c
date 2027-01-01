#include "audio/render/renderer.h"

static const uint8_t effect_details[] = {
    [EFFECT_BUFFER_MIX] = DETAIL_MIX,
    [EFFECT_AUX] = DETAIL_AUX,
    [EFFECT_DELAY] = DETAIL_DELAY,
    [EFFECT_REVERB] = DETAIL_REVERB,
    [EFFECT_FIELD] = DETAIL_FIELD,
    [EFFECT_BIQUAD] = DETAIL_BIQUAD,
    [EFFECT_LIMITER] = DETAIL_LIMITER,
    [EFFECT_CAPTURE] = DETAIL_CAPTURE,
    [EFFECT_COMPRESSOR] = DETAIL_COMPRESSOR,
};

float *durian_mix_buffer(
    struct durian_renderer *renderer, const struct mix *mix, uint32_t index)
{
    uint32_t row = mix->buffer_offset + index;
    uint32_t spare = renderer->mix_buffer_count;
    return renderer->buffers + (size_t) (row < spare ? row : spare) * FRAME;
}

static void decay_levels(
    struct durian_renderer *renderer, const struct mix *mix)
{
    float factor = renderer->sample_rate == 48000 ? 0.962189f : 0.943695f;
    for (uint32_t i = 0; i < mix->input.buffer_count; i++) {
        durian_buffer_decay(durian_mix_buffer(renderer, mix, i),
            &renderer->depop[mix->buffer_offset + i], factor,
            renderer->sample_count);
    }
}

static void render_effects(
    struct durian_renderer *renderer, uint32_t id, enum performance_type type)
{
    const struct mix *mix = &renderer->mixes[id];
    for (uint32_t i = 0; i < renderer->effect_count; i++) {
        struct effect *effect = &renderer->effects[renderer->effect_order[i]];
        uint8_t kind = effect->input.type;
        if (kind == EFFECT_NONE || effect->input.mix_id != id) {
            continue;
        }
        uint64_t start = durian_performance_start(renderer);
        durian_effect_render(renderer, effect, mix);
        durian_performance_record(
            renderer, type, effect_details[kind], mix->input.node_id, start);
    }
}

static void add_to_mix(struct durian_renderer *renderer, uint32_t id,
    const float *in, float volume, const float volumes[MIX_VOLUMES])
{
    const struct mix *mix = &renderer->mixes[id];
    for (uint32_t i = 0; i < mix->input.buffer_count; i++) {
        float product = volume * volumes[i];
        if (product != 0) {
            durian_buffer_add(durian_mix_buffer(renderer, mix, i), in, product,
                renderer->sample_count);
        }
    }
}

static void send_to_splitter(
    struct durian_renderer *renderer, const struct mix *mix)
{
    uint32_t count = mix->input.buffer_count;
    for (uint32_t i = 0; count; i++) {
        struct destination *destination = durian_splitter_destination(
            renderer, mix->input.destination_splitter, i);
        if (!destination) {
            return;
        }
        if (destination->used && destination->mix_id < renderer->mix_count) {
            const float *in =
                durian_filter_run(&destination->filter, destination->biquads,
                    durian_mix_buffer(renderer, mix, i % count),
                    renderer->scratch, renderer->sample_count);
            add_to_mix(renderer, destination->mix_id, in, mix->input.volume,
                destination->levels.current);
        }
    }
}

static void send(struct durian_renderer *renderer, const struct mix *mix)
{
    const struct mix_input *input = &mix->input;
    if (input->destination_mix == UNUSED_MIX) {
        send_to_splitter(renderer, mix);
    } else if (input->destination_mix < renderer->mix_count) {
        for (uint32_t i = 0; i < input->buffer_count; i++) {
            add_to_mix(renderer, input->destination_mix,
                durian_mix_buffer(renderer, mix, i), input->volume,
                input->volumes[i]);
        }
    }
}

void durian_mix_render(struct durian_renderer *renderer, uint32_t id)
{
    const struct mix *mix = &renderer->mixes[id];
    float volume = mix->input.volume;
    enum performance_type type =
        id == FINAL_MIX ? PERFORMANCE_FINAL_MIX : PERFORMANCE_SUB_MIX;
    uint64_t start = durian_performance_start(renderer);
    decay_levels(renderer, mix);
    render_effects(renderer, id, type);
    if (id != FINAL_MIX) {
        send(renderer, mix);
    }
    for (uint32_t i = 0; id == FINAL_MIX && i < mix->input.buffer_count; i++) {
        durian_buffer_scale(durian_mix_buffer(renderer, mix, i), volume,
            volume, renderer->sample_count);
    }
    durian_performance_record(
        renderer, type, DETAIL_NONE, mix->input.node_id, start);
}
