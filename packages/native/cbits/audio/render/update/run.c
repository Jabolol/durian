#include "audio/render/update/update.h"

struct PACKED behaviour_input {
    uint32_t revision;
    uint32_t reserved;
    uint64_t flags;
};

static bool read_behaviour(struct update *update)
{
    struct behaviour_input input;
    durian_update_read(update, &update->header, sizeof(update->header));
    update->in.section = update->in.offset;
    durian_update_read(update, &input, sizeof(input));
    update->force_mapping = input.flags & 1;
    return durian_section_end(update, SECTION_BEHAVIOUR)
        && input.revision == update->renderer->user_revision;
}

static bool update_performance(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    uint32_t input[4];
    durian_update_read(update, input, sizeof(input));
    renderer->performance.target_node = input[0];
    uint32_t output[4] = {durian_performance_read(
        renderer, update->performance, update->performance_size)};
    durian_update_write(update, output, sizeof(output));
    return durian_section_end(update, SECTION_PERFORMANCE);
}

static void finish(struct update *update)
{
    const struct durian_renderer *renderer = update->renderer;
    struct stream *out = &update->out;
    uint64_t frames[2] = {renderer->elapsed_frames};
    durian_update_write(update, &update->behaviour, sizeof(update->behaviour));
    update->response.sizes[SECTION_BEHAVIOUR] = sizeof(update->behaviour);
    if (renderer->revision >= FRAME_COUNT_REVISION) {
        durian_update_write(update, frames, sizeof(frames));
        update->response.sizes[SECTION_RENDERER] = sizeof(frames);
    }
    if (!update->in.failed && !out->failed
        && update->in.offset == update->header.total_size) {
        update->response.revision = renderer->user_revision;
        update->response.total_size = (uint32_t) out->offset;
        memcpy(out->data, &update->response, sizeof(update->response));
        update->result = RESULT_OK;
    }
}

uint32_t durian_renderer_update(struct durian_renderer *renderer,
    const void *in, size_t in_size, void *out, size_t out_size,
    void *performance, size_t performance_size)
{
    const size_t header = sizeof(struct update_header);
    if (out_size < header) {
        return RESULT_INVALID_UPDATE;
    }
    struct update update = {
        .renderer = renderer,
        .result = RESULT_INVALID_UPDATE,
        .in = {.data = (uint8_t *) in, .size = in_size},
        .out = {out, out_size, .offset = header, .section = header},
        .performance = performance,
        .performance_size = performance_size,
    };
    memset(out, 0, out_size);
    os_unfair_lock_lock(&renderer->lock);
    if (read_behaviour(&update) && durian_update_pools(&update)
        && durian_update_channels(&update) && durian_update_voices(&update)
        && durian_update_effects(&update) && durian_update_splitters(&update)
        && durian_update_mixes(&update) && durian_update_sinks(&update)
        && update_performance(&update)) {
        finish(&update);
    }
    os_unfair_lock_unlock(&renderer->lock);
    return update.result;
}
