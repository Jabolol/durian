#include "audio/render/renderer.h"
#include "audio/signal/signal.h"
#include "durian/kernel/memory.h"

enum {
    RESTART_COUNT_ON_LOOP = 1,
    SKIP_RESAMPLING = 2,
};

struct adpcm_context {
    uint16_t header;
    int16_t history[2];
};

struct voice_state *durian_voice_state(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index)
{
    return &renderer->states[voice->options.channel_ids[index]];
}

void durian_state_advance(struct voice_state *state)
{
    state->valid[state->index] = false;
    state->index = (state->index + 1) % WAVE_BUFFERS;
    state->loop_count = 0;
    state->offset = 0;
    state->consumed_buffers++;
}

static int16_t pcm16_from_float(float sample)
{
    float scaled = sample * 32767;
    if (scaled >= 32767) {
        return 32767;
    }
    return scaled <= -32768 ? -32768 : (int16_t) scaled;
}

static bool decode_linear(const struct voice *voice, uint64_t address,
    uint32_t channel, uint32_t position, int16_t *out, uint32_t count)
{
    bool is_float = voice->head.format == FORMAT_FLOAT;
    uint32_t channels = voice->head.channel_count;
    uint64_t stride = channels * (is_float ? sizeof(float) : sizeof(int16_t));
    const void *in =
        durian_memory_pointer(address + position * stride, count * stride);
    const float *floats = in;
    const int16_t *integers = in;
    for (uint32_t i = 0; in && i < count; i++) {
        uint32_t index = i * channels + channel;
        out[i] = is_float ? pcm16_from_float(floats[index]) : integers[index];
    }
    return in;
}

static bool decode_adpcm(const struct voice *voice, const struct wave *wave,
    struct voice_state *state, uint32_t position, int16_t *out, uint32_t count)
{
    uint32_t first = position / ADPCM_FRAME_SAMPLES;
    uint32_t last = (position + count - 1) / ADPCM_FRAME_SAMPLES;
    const struct adpcm_context *context = NULL;
    if (!state->offset && wave->context_address) {
        context =
            durian_memory_pointer(wave->context_address, sizeof(*context));
    }
    if (context) {
        memcpy(state->adpcm, context->history, sizeof(state->adpcm));
    }
    const uint8_t *data = durian_memory_pointer(
        wave->address + (uint64_t) first * ADPCM_FRAME_BYTES,
        (uint64_t) (last - first + 1) * ADPCM_FRAME_BYTES);
    const int16_t *coefficients = durian_memory_pointer(
        voice->route.data_address, ADPCM_COEFFICIENTS * sizeof(int16_t));
    if (!data || !coefficients) {
        return false;
    }
    durian_adpcm_decode(data, coefficients, position % ADPCM_FRAME_SAMPLES,
        state->adpcm, out, count);
    return true;
}

static bool decode(const struct voice *voice, struct voice_state *state,
    uint32_t channel, uint32_t position, int16_t *out, uint32_t count)
{
    const struct wave *wave = &voice->waves[state->index];
    switch (voice->head.format) {
        case FORMAT_PCM16:
        case FORMAT_FLOAT:
            return decode_linear(
                voice, wave->address, channel, position, out, count);
        case FORMAT_ADPCM:
            return decode_adpcm(voice, wave, state, position, out, count);
        default: return false;
    }
}

static void finish_wave(const struct wave *wave, struct voice_state *state)
{
    durian_state_advance(state);
    if (wave->end_of_stream) {
        state->played_samples = 0;
    }
}

static void reach_end(const struct durian_renderer *renderer,
    const struct voice *voice, struct voice_state *state)
{
    const struct wave *wave = &voice->waves[state->index];
    bool limited =
        renderer->revision >= LOOP_RANGE_REVISION && wave->loop_count >= 0;
    if (!wave->loop || (limited && state->loop_count >= wave->loop_count)) {
        finish_wave(wave, state);
        return;
    }
    state->loop_count++;
    state->offset = 0;
    if (voice->options.decoding_flags & RESTART_COUNT_ON_LOOP) {
        state->played_samples = 0;
    }
}

static uint32_t decode_wave(const struct durian_renderer *renderer,
    const struct voice *voice, struct voice_state *state, uint32_t channel,
    int16_t *out, uint32_t wanted)
{
    const struct wave *wave = &voice->waves[state->index];
    bool in_loop = renderer->revision >= LOOP_RANGE_REVISION
        && state->loop_count > 0 && wave->loop_end > wave->loop_start;
    int32_t start = in_loop ? wave->loop_start : wave->start;
    int32_t end = in_loop ? wave->loop_end : wave->end;
    int64_t left = (int64_t) end - start - state->offset;
    uint32_t taken = left < wanted ? (uint32_t) left : wanted;
    uint32_t position = (uint32_t) (start + state->offset);
    if (left <= 0 || !decode(voice, state, channel, position, out, taken)) {
        finish_wave(wave, state);
        return 0;
    }
    state->offset += (int32_t) taken;
    state->played_samples += taken;
    if (taken == left) {
        reach_end(renderer, voice, state);
    }
    return taken;
}

static void decode_waves(const struct durian_renderer *renderer,
    const struct voice *voice, struct voice_state *state, uint32_t channel,
    int16_t *out, uint32_t count)
{
    uint32_t done = 0;
    while (done < count && state->valid[state->index]) {
        done += decode_wave(
            renderer, voice, state, channel, out + done, count - done);
    }
    memset(out + done, 0, (count - done) * sizeof(int16_t));
}

static void resample(struct durian_renderer *renderer,
    const struct voice *voice, struct voice_state *state, uint32_t channel)
{
    int16_t *decoded = renderer->decoded;
    float *out = renderer->voice_buffer;
    uint32_t count = renderer->sample_count;
    uint8_t quality = voice->options.quality;
    double ratio = (double) voice->head.pitch * voice->head.sample_rate
        / renderer->sample_rate;
    uint32_t taps =
        quality == QUALITY_HIGH ? RESAMPLER_TAPS_HIGH : RESAMPLER_TAPS;
    if (!(ratio >= 0 && ratio * count + 1 + taps <= DECODED_MAX)) {
        memset(out, 0, count * sizeof(float));
        return;
    }

    uint64_t step = (uint64_t) (ratio * 0x1p32);
    uint64_t end = state->fraction + step * count;
    uint32_t needed = (uint32_t) (end >> 32);
    size_t kept = taps * sizeof(int16_t);
    memcpy(decoded, state->history, kept);
    decode_waves(renderer, voice, state, channel, decoded + taps, needed);
    durian_resampler_run(&renderer->resampler, quality, decoded, step,
        state->fraction, out, count);
    memcpy(state->history, decoded + needed, kept);
    state->fraction = (uint32_t) end;
}

void durian_voice_load(struct durian_renderer *renderer,
    const struct voice *voice, uint32_t index)
{
    struct voice_state *state = durian_voice_state(renderer, voice, index);
    uint32_t count = renderer->sample_count;
    if (!(voice->options.decoding_flags & SKIP_RESAMPLING)) {
        resample(renderer, voice, state, index);
        return;
    }
    decode_waves(renderer, voice, state, index, renderer->decoded, count);
    for (uint32_t i = 0; i < count; i++) {
        renderer->voice_buffer[i] = renderer->decoded[i];
    }
}
