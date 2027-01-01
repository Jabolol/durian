#include "audio/render/renderer.h"

struct destination *durian_splitter_destination(
    struct durian_renderer *renderer, uint32_t splitter, uint32_t index)
{
    if (splitter >= renderer->splitter_count) {
        return NULL;
    }
    uint32_t id = renderer->splitters[splitter];
    for (; id != NO_DESTINATION && index; index--) {
        id = renderer->destinations[id].next;
    }
    return id == NO_DESTINATION ? NULL : &renderer->destinations[id];
}

static void adjust_mix(
    struct durian_renderer *renderer, uint32_t id, uint32_t change)
{
    if (id < renderer->mix_count) {
        renderer->mix_inputs[id] += change;
        if (!renderer->mix_inputs[id]) {
            renderer->mix_order[renderer->mix_order_count++] = id;
        }
    }
}

static void adjust_outputs(
    struct durian_renderer *renderer, uint32_t id, uint32_t change)
{
    const struct mix_input *mix = &renderer->mixes[id].input;
    if (id == FINAL_MIX || !mix->used) {
        return;
    }
    if (mix->destination_mix != UNUSED_MIX) {
        adjust_mix(renderer, mix->destination_mix, change);
        return;
    }
    const struct destination *destination;
    for (uint32_t i = 0; (destination = durian_splitter_destination(
                              renderer, mix->destination_splitter, i));
        i++) {
        adjust_mix(renderer, destination->mix_id, change);
    }
}

bool durian_mixes_sort(struct durian_renderer *renderer)
{
    uint32_t offset = 0;
    memset(renderer->mix_inputs, 0, renderer->mix_count * sizeof(uint32_t));
    for (uint32_t i = 0; i < renderer->mix_count; i++) {
        adjust_outputs(renderer, i, 1);
        renderer->mixes[i].buffer_offset = offset;
        offset += renderer->mixes[i].input.buffer_count;
    }
    renderer->mix_order_count = 0;
    for (uint32_t i = 0; i < renderer->mix_count; i++) {
        adjust_mix(renderer, i, 0);
    }
    for (uint32_t i = 0; i < renderer->mix_order_count; i++) {
        adjust_outputs(renderer, renderer->mix_order[i], -1u);
    }
    return renderer->mix_order_count == renderer->mix_count
        || !renderer->splitter_count;
}
