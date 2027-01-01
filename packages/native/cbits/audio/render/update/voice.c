#include "audio/render/update/update.h"
#include "audio/signal/signal.h"

struct PACKED channel_input {
    uint32_t id;
    float volumes[MIX_VOLUMES];
    uint8_t used;
    uint8_t reserved[11];
};

struct PACKED voice_tail {
    struct voice_route route;
    struct wave waves[WAVE_BUFFERS];
    struct voice_options options;
};

struct PACKED voice_output {
    uint64_t played_samples;
    uint32_t consumed_buffers;
    uint32_t dropped;
};

static bool has_valid_channels(const struct durian_renderer *renderer,
    const struct voice_head *head, const struct voice_options *options)
{
    if (head->id >= renderer->voice_count || head->channel_count > CHANNELS) {
        return false;
    }
    for (uint32_t i = 0; i < head->channel_count; i++) {
        if (options->channel_ids[i] >= renderer->voice_count) {
            return false;
        }
    }
    return true;
}

static void create_voice(struct voice *voice)
{
    *voice = (struct voice) {
        .is_new = true,
        .waves_mapped = true,
        .play_state = PLAY_STOPPED,
        .previous_play_state = PLAY_STOPPED,
    };
    for (uint32_t i = 0; i < WAVE_BUFFERS; i++) {
        voice->waves[i].sent = true;
    }
}

static void update_state(struct voice *voice)
{
    enum play_state requested = voice->head.play_state;
    bool stopped = voice->play_state == PLAY_STOPPED;
    if (requested < PLAY_STOPPED && !(stopped && requested == PLAY_STOPPING)) {
        voice->play_state = requested;
    }
}

static void update_route(struct update *update, struct voice *voice,
    const struct voice_route *route)
{
    bool moved = !voice->data_mapped
        || voice->route.data_address != route->data_address
        || voice->route.data_size != route->data_size;
    voice->route = *route;
    if (voice->head.format != FORMAT_ADPCM) {
        voice->data_mapped = true;
    } else if (moved) {
        voice->data_mapped = durian_update_attach(
            update, route->data_address, route->data_size);
    }
}

static uint64_t bytes_for(uint8_t format, uint32_t samples)
{
    uint32_t rest = samples % ADPCM_FRAME_SAMPLES;
    uint64_t whole =
        (uint64_t) (samples / ADPCM_FRAME_SAMPLES) * ADPCM_FRAME_BYTES;
    switch (format) {
        case FORMAT_PCM16: return samples * sizeof(int16_t);
        case FORMAT_FLOAT: return samples * sizeof(float);
        case FORMAT_ADPCM: return whole + (rest + 1) / 2 + (rest > 0);
        default: return 0;
    }
}

static bool is_valid(uint8_t format, const struct wave *wave)
{
    return wave->start >= 0 && wave->end >= 0
        && bytes_for(format, (uint32_t) wave->start) <= wave->size
        && bytes_for(format, (uint32_t) wave->end) <= wave->size;
}

static void update_wave(struct update *update, struct voice *voice,
    uint32_t index, const struct wave *input)
{
    struct wave *wave = &voice->waves[index];
    if (input->sent && voice->waves_mapped) {
        return;
    }
    if (!is_valid(voice->head.format, input)) {
        durian_update_report(update, RESULT_INVALID_UPDATE, input->address);
        return;
    }

    *wave = *input;
    wave->sent = false;
    voice->waves_mapped =
        durian_update_attach(update, wave->address, wave->size);
    if (voice->head.format != FORMAT_ADPCM
        || update->renderer->revision < LOOP_CONTEXT_REVISION) {
        wave->context_address = 0;
    }
    if (wave->context_address) {
        voice->waves_mapped &= durian_update_attach(
            update, wave->context_address, wave->context_size);
    }
}

static bool update_voice(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    struct voice_head head;
    struct biquad biquads[BIQUADS];
    struct voice_tail tail;
    struct voice_output output = {0};
    durian_update_read(update, &head, sizeof(head));
    durian_update_biquads(update, biquads);
    durian_update_read(update, &tail, sizeof(tail));
    if (head.in_use) {
        if (!has_valid_channels(renderer, &head, &tail.options)) {
            return false;
        }
        struct voice *voice = &renderer->voices[head.id];
        if (head.is_new) {
            create_voice(voice);
        }
        voice->head = head;
        voice->options = tail.options;
        voice->flush_count += renderer->revision >= FLUSH_REVISION
            ? tail.options.flush_count
            : 0;
        memcpy(voice->biquads, biquads, sizeof(biquads));
        update_state(voice);
        update_route(update, voice, &tail.route);
        for (uint32_t i = 0; i < WAVE_BUFFERS; i++) {
            update_wave(update, voice, i, &tail.waves[i]);
        }
        if (!voice->is_new && head.channel_count) {
            const struct voice_state *state =
                durian_voice_state(renderer, voice, 0);
            output.played_samples = state->played_samples;
            output.consumed_buffers = state->consumed_buffers;
        }
    }
    durian_update_write(update, &output, sizeof(output));
    return true;
}

bool durian_update_channels(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    for (uint32_t i = 0; i < renderer->voice_count; i++) {
        struct channel_input input;
        durian_update_read(update, &input, sizeof(input));
        if (input.used) {
            memcpy(renderer->channels[i].current, input.volumes,
                sizeof(input.volumes));
        }
    }
    return durian_section_end(update, SECTION_CHANNELS);
}

bool durian_update_voices(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    for (uint32_t i = 0; i < renderer->voice_count; i++) {
        renderer->voices[i].head.in_use = false;
    }
    for (uint32_t i = 0; i < renderer->voice_count; i++) {
        if (!update_voice(update)) {
            return false;
        }
    }
    return durian_section_end(update, SECTION_VOICES);
}
