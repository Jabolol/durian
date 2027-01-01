#include "audio/render/renderer.h"
#include "durian/kernel/memory.h"

static const float *final_buffer(
    struct durian_renderer *renderer, uint32_t index)
{
    return durian_mix_buffer(renderer, &renderer->mixes[FINAL_MIX], index);
}

static void fold(struct durian_renderer *renderer,
    const struct device_sink *device, uint32_t side, float *out)
{
    static const float standard[DOWNMIX_GAINS] = {1, 0.707f, 0.251f, 0.707f};
    const uint32_t sources[DOWNMIX_GAINS] = {side, 2, 3, 4 + side};
    memset(out, 0, FRAME * sizeof(float));
    for (uint32_t i = 0; i < DOWNMIX_GAINS; i++) {
        durian_buffer_add(out,
            final_buffer(renderer, device->inputs[sources[i]]),
            device->downmix_enabled ? device->downmix[i] : standard[i],
            renderer->sample_count);
    }
}

static void render_side(struct durian_renderer *renderer, struct sink *sink,
    uint32_t side, float *out)
{
    const struct device_sink *device = &sink->input.device;
    const float *source = out;
    if (device->input_count >= CHANNELS) {
        fold(renderer, device, side, out);
    } else {
        source = final_buffer(
            renderer, device->inputs[device->input_count > 1 ? side : 0]);
    }
    if (renderer->sample_count != FRAME) {
        durian_buffer_upsample(
            renderer->upsampler, sink->upsampler[side], source, out);
    } else if (source != out) {
        memcpy(out, source, FRAME * sizeof(float));
    }
}

static void render_device(struct durian_renderer *renderer, struct sink *sink)
{
    if (!sink->input.device.input_count) {
        return;
    }
    render_side(renderer, sink, 0, renderer->voice_buffer);
    render_side(renderer, sink, 1, renderer->scratch);
    durian_buffer_interleave(
        renderer->voice_buffer, renderer->scratch, renderer->samples, FRAME);
}

static void render_circular(
    struct durian_renderer *renderer, struct sink *sink)
{
    const struct circular_sink *ring = &sink->input.circular;
    uint32_t block = renderer->sample_count * (uint32_t) sizeof(int16_t);
    sink->last_written = sink->written;
    sink->written = sink->offset;
    for (uint32_t i = 0; i < ring->input_count && i < CHANNELS; i++) {
        if (sink->offset + block > ring->size) {
            sink->offset = 0;
        }
        int16_t *out =
            durian_memory_pointer(ring->address + sink->offset, block);
        if (!out || block > ring->size) {
            return;
        }
        durian_buffer_store(final_buffer(renderer, ring->inputs[i]), out,
            renderer->sample_count);
        sink->offset = (sink->offset + block) % ring->size;
    }
}

void durian_sink_render(struct durian_renderer *renderer, struct sink *sink)
{
    uint64_t start = durian_performance_start(renderer);
    if (sink->input.type == SINK_DEVICE) {
        render_device(renderer, sink);
    }
    if (sink->input.type == SINK_CIRCULAR) {
        render_circular(renderer, sink);
    }
    durian_performance_record(
        renderer, PERFORMANCE_SINK, DETAIL_NONE, sink->input.node_id, start);
}
