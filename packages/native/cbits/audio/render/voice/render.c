#include "audio/render/renderer.h"

static bool is_audible(const struct voice *voice)
{
    bool connected = voice->route.mix_id != UNUSED_MIX
        || voice->route.splitter_id != UNUSED_SPLITTER;
    return voice->head.in_use && voice->route.wave_count
        && voice->head.channel_count && voice->data_mapped
        && voice->waves_mapped && connected;
}

static void restart(struct durian_renderer *renderer, struct voice *voice)
{
    for (uint32_t i = 0; i < voice->head.channel_count; i++) {
        *durian_voice_state(renderer, voice, i) = (struct voice_state) {0};
        levels_settle(&renderer->channels[voice->options.channel_ids[i]]);
    }
    voice->previous_volume = voice->head.volume;
    voice->is_new = false;
}

static void flush(struct durian_renderer *renderer, struct voice *voice)
{
    uint32_t index = voice->route.wave_index % WAVE_BUFFERS;
    for (; voice->flush_count; voice->flush_count--) {
        voice->waves[index].sent = true;
        for (uint32_t i = 0; i < voice->head.channel_count; i++) {
            struct voice_state *state = durian_voice_state(renderer, voice, i);
            if (state->index == index) {
                durian_state_advance(state);
            }
            state->valid[index] = false;
        }
        index = (index + 1) % WAVE_BUFFERS;
    }
}

static void stop(struct durian_renderer *renderer, struct voice *voice)
{
    for (uint32_t i = 0; i < voice->head.channel_count; i++) {
        struct voice_state *state = durian_voice_state(renderer, voice, i);
        uint32_t dropped = 0;
        for (uint32_t wave = 0; wave < WAVE_BUFFERS; wave++) {
            voice->waves[wave].sent = true;
            dropped += state->valid[wave];
        }
        *state = (struct voice_state) {
            .index = (state->index + dropped) % WAVE_BUFFERS,
            .consumed_buffers = state->consumed_buffers + dropped,
            .last_sample = state->last_sample,
            .filter = state->filter,
        };
    }
    voice->play_state = PLAY_STOPPED;
}

static bool queue(struct durian_renderer *renderer, struct voice *voice)
{
    bool queued = false;
    for (uint32_t wave = 0; wave < WAVE_BUFFERS; wave++) {
        for (uint32_t i = 0; i < voice->head.channel_count; i++) {
            durian_voice_state(renderer, voice, i)->valid[wave] |=
                !voice->waves[wave].sent;
        }
        voice->waves[wave].sent = true;
        queued |= durian_voice_state(renderer, voice, 0)->valid[wave];
    }
    return queued;
}

static void render_channel(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index)
{
    struct voice_state *state = durian_voice_state(renderer, voice, index);
    uint32_t count = renderer->sample_count;
    float *buffer = renderer->voice_buffer;
    durian_voice_load(renderer, voice, index);
    durian_filter_run(&state->filter, voice->biquads, buffer, buffer, count);
    durian_buffer_scale(
        buffer, voice->previous_volume, voice->head.volume, count);
    state->last_sample = buffer[count - 1];
    durian_voice_send(renderer, voice, index, buffer, 0);
}

static void fade_channel(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index)
{
    struct voice_state *state = durian_voice_state(renderer, voice, index);
    durian_voice_send(renderer, voice, index, NULL, state->last_sample);
    state->last_sample = 0;
}

static void render(struct durian_renderer *renderer, struct voice *voice)
{
    bool started = voice->play_state == PLAY_STARTED;
    bool audible = started && queue(renderer, voice);
    if (voice->play_state == PLAY_STOPPING) {
        stop(renderer, voice);
    }
    bool fading = started || voice->previous_play_state == PLAY_STARTED;
    for (uint32_t i = 0; i < voice->head.channel_count; i++) {
        if (audible) {
            render_channel(renderer, voice, i);
        } else if (fading) {
            fade_channel(renderer, voice, i);
        }
    }
    if (audible) {
        voice->previous_volume = voice->head.volume;
    } else if (!started && fading) {
        voice->previous_volume = 0;
    }
    voice->previous_play_state = voice->play_state;
}

void durian_voice_render(struct durian_renderer *renderer, struct voice *voice)
{
    if (!is_audible(voice)) {
        return;
    }
    uint32_t node = voice->head.node_id;
    uint8_t format = voice->head.format;
    enum performance_detail detail = format == FORMAT_ADPCM ? DETAIL_ADPCM
        : format == FORMAT_FLOAT                            ? DETAIL_FLOAT
                                                            : DETAIL_PCM16;
    uint64_t start = durian_performance_start(renderer);
    if (voice->is_new) {
        restart(renderer, voice);
    }
    flush(renderer, voice);
    render(renderer, voice);
    durian_performance_record(
        renderer, PERFORMANCE_VOICE, detail, node, start);
    durian_performance_record(
        renderer, PERFORMANCE_VOICE, DETAIL_NONE, node, start);
}
