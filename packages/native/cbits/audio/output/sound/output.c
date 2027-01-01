#include <assert.h>
#include <string.h>

#include "audio/output/sound/sound.h"
#include "durian/kernel/memory.h"

#define CHANNELS_MAX 6

static void read_guest(uint64_t address, uint8_t *out, uint64_t size)
{
    while (size > 0) {
        uint64_t piece = DURIAN_PAGE_SIZE - address % DURIAN_PAGE_SIZE;
        piece = piece < size ? piece : size;
        const uint8_t *in = durian_memory_pointer(address, piece);
        if (in) {
            memcpy(out, in, piece);
        } else {
            memset(out, 0, piece);
        }
        address += piece;
        out += piece;
        size -= piece;
    }
}

static void send_buffers(struct durian_output *output)
{
    struct durian_stream *stream = output->stream;
    uint64_t frame = stream->channels * sizeof(int16_t);
    int16_t samples[TICK * CHANNELS_MAX];
    while (output->sent < output->appended) {
        struct buffer *buffer = &output->buffers[output->sent % BUFFERS];
        uint64_t left = (buffer->size - buffer->sent) / frame;
        uint32_t frames = left < TICK ? (uint32_t) left : TICK;
        read_guest(buffer->address + buffer->sent, (uint8_t *) samples,
            frames * frame);
        uint32_t taken = stream_write(stream, samples, frames);
        buffer->sent += taken * frame;
        buffer->end = stream->written;
        output->sent += left == taken;
        if (taken < frames) {
            return;
        }
    }
}

static void finish_buffers(struct durian_output *output)
{
    uint64_t played = output->stream->played;
    uint64_t before = output->finished;
    while (output->finished < output->sent
        && output->buffers[output->finished % BUFFERS].end <= played) {
        output->finished++;
    }
    if (output->finished != before) {
        durian_event_signal(output->event);
    }
}

void output_play(struct durian_output *output)
{
    if (output->stream) {
        send_buffers(output);
        finish_buffers(output);
    }
}

struct durian_output *durian_output_create(
    uint32_t channels, struct object *event)
{
    sound_start();
    os_unfair_lock_lock(&sound.lock);
    uint32_t index = 0;
    while (index < OUTPUTS && sound.outputs[index].stream) {
        index++;
    }
    assert(index < OUTPUTS && "too many audio outputs");
    struct durian_stream *stream = stream_open(channels, 0);
    sound.outputs[index] =
        (struct durian_output) {.stream = stream, .event = event};
    os_unfair_lock_unlock(&sound.lock);
    return stream ? &sound.outputs[index] : NULL;
}

void durian_output_destroy(struct durian_output *output)
{
    os_unfair_lock_lock(&sound.lock);
    struct durian_stream *stream = output->stream;
    output->stream = NULL;
    os_unfair_lock_unlock(&sound.lock);
    stream->state = STREAM_CLOSING;
}

void durian_output_run(struct durian_output *output, bool running)
{
    output->stream->running = running;
}

bool durian_output_append(struct durian_output *output, uint64_t tag,
    uint64_t address, uint64_t size)
{
    os_unfair_lock_lock(&sound.lock);
    bool fits = output->appended - output->released < BUFFERS;
    if (fits) {
        output->buffers[output->appended++ % BUFFERS] =
            (struct buffer) {.tag = tag, .address = address, .size = size};
        send_buffers(output);
    }
    os_unfair_lock_unlock(&sound.lock);
    return fits;
}

uint32_t durian_output_release(
    struct durian_output *output, uint64_t *tags, uint32_t capacity)
{
    uint32_t count = 0;
    os_unfair_lock_lock(&sound.lock);
    while (count < capacity && output->released < output->finished) {
        tags[count++] = output->buffers[output->released++ % BUFFERS].tag;
    }
    os_unfair_lock_unlock(&sound.lock);
    return count;
}

uint32_t durian_output_pending(struct durian_output *output)
{
    os_unfair_lock_lock(&sound.lock);
    uint32_t count = (uint32_t) (output->appended - output->finished);
    os_unfair_lock_unlock(&sound.lock);
    return count;
}

bool durian_output_contains(struct durian_output *output, uint64_t tag)
{
    bool found = false;
    os_unfair_lock_lock(&sound.lock);
    for (uint64_t i = output->released; i < output->appended; i++) {
        found |= output->buffers[i % BUFFERS].tag == tag;
    }
    os_unfair_lock_unlock(&sound.lock);
    return found;
}

void durian_output_flush(struct durian_output *output)
{
    os_unfair_lock_lock(&sound.lock);
    output->stream->discarded = output->stream->written;
    output->sent = output->appended;
    output->finished = output->appended;
    durian_event_signal(output->event);
    os_unfair_lock_unlock(&sound.lock);
}

void durian_output_set_volume(struct durian_output *output, float volume)
{
    output->stream->volume = volume;
}

uint64_t durian_output_played(struct durian_output *output)
{
    return output->stream->played;
}
