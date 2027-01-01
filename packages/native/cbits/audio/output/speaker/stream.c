#include <math.h>
#include <string.h>

#include "audio/output/speaker/speaker.h"

#define SURROUND    6
#define TAIL_DECAY  0.98f
#define TAIL_SILENT 1e-5f

struct durian_stream *stream_open(uint32_t channels, uint32_t lead)
{
    if (channels != 1 && channels != 2 && channels != SURROUND) {
        return NULL;
    }
    for (uint32_t i = 0; i < STREAMS; i++) {
        struct durian_stream *stream = &speaker.streams[i];
        if (stream->state == STREAM_FREE) {
            memset(stream, 0, offsetof(struct durian_stream, samples));
            stream->volume = 1;
            stream->channels = channels;
            stream->lead = lead;
            stream->filling = lead > 0;
            stream->state = STREAM_OPEN;
            return stream;
        }
    }
    return NULL;
}

static int16_t saturate(float sample)
{
    return (int16_t) lrintf(fminf(fmaxf(sample, INT16_MIN), INT16_MAX));
}

static void store_frame(uint32_t channels, const int16_t *in, int16_t out[2])
{
    if (channels != SURROUND) {
        out[0] = in[0];
        out[1] = in[channels - 1];
        return;
    }

    float middle = 0.707f * in[2] + 0.251f * in[3];
    out[0] = saturate(in[0] + middle + 0.707f * in[4]);
    out[1] = saturate(in[1] + middle + 0.707f * in[5]);
}

uint32_t stream_write(
    struct durian_stream *stream, const int16_t *samples, uint32_t frames)
{
    uint64_t written = stream->written;
    uint64_t space = STREAM_CAPACITY - (written - stream->played);
    uint32_t taken = space < frames ? (uint32_t) space : frames;
    for (uint32_t i = 0; i < taken; i++) {
        store_frame(stream->channels, samples + i * stream->channels,
            stream->samples[(written + i) % STREAM_CAPACITY]);
    }
    stream->written = written + taken;
    return taken;
}

static void add_tail(struct durian_stream *stream, float *out, uint32_t frames)
{
    if (stream->tail[0] == 0 && stream->tail[1] == 0) {
        return;
    }

    for (uint32_t i = 0; i < frames; i++) {
        for (uint32_t side = 0; side < 2; side++) {
            stream->tail[side] *= TAIL_DECAY;
            out[i * 2 + side] += stream->tail[side];
        }
    }
    if (fabsf(stream->tail[0]) + fabsf(stream->tail[1]) < TAIL_SILENT) {
        memset(stream->tail, 0, sizeof(stream->tail));
    }
}

static void add_samples(
    struct durian_stream *stream, uint64_t from, float *out, uint32_t frames)
{
    float volume = stream->volume;
    float gain = stream->gain / 32768;
    float step = (volume / 32768 - gain) / (float) frames;
    const int16_t *in = NULL;
    for (uint32_t i = 0; i < frames; i++) {
        in = stream->samples[(from + i) % STREAM_CAPACITY];
        gain += step;
        out[i * 2] += (float) in[0] * gain;
        out[i * 2 + 1] += (float) in[1] * gain;
    }
    stream->tail[0] = (float) in[0] * gain;
    stream->tail[1] = (float) in[1] * gain;
    stream->gain = volume;
}

static void mix_stream(
    struct durian_stream *stream, float *out, uint32_t frames)
{
    uint64_t discarded = stream->discarded;
    uint64_t queued = stream->written;
    uint64_t played = stream->played;
    if (discarded > played) {
        played = discarded;
        stream->filling = stream->lead > 0;
    }

    queued -= played;
    bool running = stream->running;
    bool was_playing = stream->gain > 0;
    uint32_t taken = 0;
    if (running && (!stream->filling || queued >= stream->lead + frames)) {
        stream->filling = false;
        taken = queued < frames ? (uint32_t) queued : frames;
    }
    if (taken) {
        add_samples(stream, played, out, taken);
    }
    if (taken < frames) {
        add_tail(stream, out + taken * 2, frames - taken);
        stream->gain = 0;
        if (running && (taken || was_playing)) {
            stream->filling = stream->lead > 0;
        }
    }
    stream->played = played + taken;
}

void speaker_mix(float *out, uint32_t frames)
{
    memset(out, 0, frames * 2 * sizeof(float));
    for (uint32_t i = 0; i < STREAMS; i++) {
        struct durian_stream *stream = &speaker.streams[i];
        enum stream_state state = stream->state;
        if (state == STREAM_OPEN) {
            mix_stream(stream, out, frames);
        } else if (state == STREAM_CLOSING) {
            stream->state = STREAM_FREE;
        }
    }
}
