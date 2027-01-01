#include "audio/render/update/update.h"

static void update_sink(
    struct update *update, struct sink *sink, const struct sink_input *input)
{
    const struct circular_sink *old = &sink->input.circular;
    const struct circular_sink *new = &input->circular;
    bool retyped = sink->input.type != input->type;
    if (!input->used) {
        sink->input.type = input->type;
        sink->input.used = false;
        return;
    }
    if (input->type == SINK_DEVICE && retyped) {
        memset(sink->upsampler, 0, sizeof(sink->upsampler));
    }
    if (input->type == SINK_CIRCULAR
        && (retyped || old->address != new->address
            || old->size != new->size)) {
        durian_update_attach(update, new->address, new->size);
        sink->offset = 0;
        sink->written = 0;
        sink->last_written = 0;
    }
    sink->input = *input;
}

bool durian_update_sinks(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    for (uint32_t i = 0; i < renderer->sink_count; i++) {
        struct sink *sink = &renderer->sinks[i];
        struct sink_input input;
        durian_update_read(update, &input, sizeof(input));
        update_sink(update, sink, &input);
        uint32_t output[8] = {sink->last_written};
        durian_update_write(update, output, sizeof(output));
    }
    return durian_section_end(update, SECTION_SINKS);
}
