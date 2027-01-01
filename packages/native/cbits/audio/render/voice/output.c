#include "audio/render/renderer.h"

static const struct mix *used_mix(
    const struct durian_renderer *renderer, uint32_t id)
{
    bool used = id < renderer->mix_count && renderer->mixes[id].input.used;
    return used ? &renderer->mixes[id] : NULL;
}

static void send(struct durian_renderer *renderer, const struct mix *mix,
    const struct levels *levels, const float *in, float fading)
{
    for (uint32_t i = 0; i < mix->input.buffer_count; i++) {
        if (in) {
            durian_buffer_add_ramp(durian_mix_buffer(renderer, mix, i), in,
                levels->previous[i], levels->current[i],
                renderer->sample_count);
        } else {
            renderer->depop[mix->buffer_offset + i] +=
                fading * levels->previous[i];
        }
    }
}

void durian_voice_send(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index, const float *in, float fading)
{
    struct levels *levels =
        &renderer->channels[voice->options.channel_ids[index]];
    const struct mix *mix = used_mix(renderer, voice->route.mix_id);
    if (mix) {
        send(renderer, mix, levels, in, fading);
        if (in) {
            levels_settle(levels);
        }
    }
    if (voice->route.mix_id != UNUSED_MIX) {
        return;
    }
    struct destination *destination;
    while ((destination = durian_splitter_destination(
                renderer, voice->route.splitter_id, index))) {
        mix = used_mix(renderer, destination->mix_id);
        if (destination->used && mix) {
            const float *filtered = in
                ? durian_filter_run(&destination->filter, destination->biquads,
                      in, renderer->scratch, renderer->sample_count)
                : NULL;
            send(renderer, mix, &destination->levels, filtered, fading);
            destination->mixed |= in != NULL;
        }
        index += voice->head.channel_count;
    }
}
