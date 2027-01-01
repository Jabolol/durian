#include <arm_neon.h>

#include "audio/render/renderer.h"
#include "durian/kernel/memory.h"

struct PACKED ring_position {
    uint32_t read;
    uint32_t write;
    uint32_t lost;
    uint32_t total;
    uint32_t reserved[12];
};

struct PACKED ring {
    struct ring_position client;
    struct ring_position renderer;
    int32_t samples[];
};

uint64_t durian_ring_size(const struct ring_parameter *parameter)
{
    return sizeof(struct ring)
        + (uint64_t) parameter->storage_samples * sizeof(int32_t);
}

static struct ring *open_ring(
    const struct ring_parameter *parameter, uint64_t address)
{
    return address && parameter->storage_samples
        ? durian_memory_pointer(address, durian_ring_size(parameter))
        : NULL;
}

static void reset(struct ring *ring)
{
    if (ring) {
        memset(&ring->renderer, 0, offsetof(struct ring_position, reserved));
    }
}

static uint32_t write_samples(struct ring *ring, uint32_t limit,
    uint32_t position, const float *in, uint32_t count)
{
    for (uint32_t i = 0; i < count; i++) {
        ring->samples[(position + i) % limit] = vcvtns_s32_f32(in[i]);
    }
    return (position + count) % limit;
}

static uint32_t read_samples(const struct ring *ring, uint32_t limit,
    uint32_t position, float *out, uint32_t count)
{
    for (uint32_t i = 0; i < count; i++) {
        out[i] = (float) ring->samples[(position + i) % limit];
    }
    return (position + count) % limit;
}

void durian_aux_render(struct effect *effect, const struct routing *routing)
{
    const struct ring_parameter *parameter = &effect->input.ring;
    uint32_t limit = parameter->storage_samples;
    struct ring *send = open_ring(parameter, parameter->send_info);
    struct ring *receive = open_ring(parameter, parameter->return_info);
    if (!effect->input.enabled || !send || !receive) {
        reset(send);
        reset(receive);
        durian_effect_bypass(routing);
        return;
    }

    uint32_t write = send->renderer.write % limit;
    uint32_t read = receive->renderer.read % limit;
    for (uint32_t i = 0; i < routing->channels; i++) {
        write =
            write_samples(send, limit, write, routing->in[i], routing->count);
        read = read_samples(
            receive, limit, read, routing->out[i], routing->count);
    }
    send->renderer.write = write;
    receive->renderer.read = read;
}

void durian_capture_render(
    struct effect *effect, const struct routing *routing)
{
    const struct ring_parameter *parameter = &effect->input.ring;
    struct ring *ring = open_ring(parameter, parameter->send_info);
    if (!effect->input.enabled || !ring) {
        reset(ring);
        return;
    }

    uint32_t limit = parameter->storage_samples;
    uint32_t written = routing->channels * routing->count;
    struct ring_position *position = &ring->renderer;
    uint32_t write = position->write % limit;
    for (uint32_t i = 0; i < routing->channels; i++) {
        write =
            write_samples(ring, limit, write, routing->in[i], routing->count);
    }
    uint32_t unread = position->total - ring->client.total + written;
    if (unread > limit) {
        position->lost += unread - limit < written ? unread - limit : written;
    }
    position->write = write;
    position->total += written;
}
