#include "audio/render/update/update.h"

struct PACKED mix_header {
    uint32_t magic;
    uint32_t count;
    uint8_t reserved[24];
};

static void read_mixes(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    bool has_header = renderer->revision >= MIX_HEADER_REVISION;
    struct mix_header header = {.count = renderer->mix_count};
    if (has_header) {
        durian_update_read(update, &header, sizeof(header));
    }
    for (uint32_t i = 0; i < header.count && !update->in.failed; i++) {
        struct mix_input input;
        durian_update_read(update, &input, sizeof(input));
        uint32_t id = has_header ? input.mix_id : i;
        input.buffer_count = input.used ? input.buffer_count : 0;
        if (id < renderer->mix_count) {
            renderer->mixes[id].input = input;
        }
    }
}

bool durian_update_mixes(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    uint64_t total = 0;
    read_mixes(update);
    bool valid = durian_section_end(update, SECTION_MIXES);
    for (uint32_t i = 0; i < renderer->mix_count; i++) {
        total += renderer->mixes[i].input.buffer_count;
        valid &= renderer->mixes[i].input.buffer_count <= MIX_VOLUMES;
    }
    if (!valid || total > renderer->mix_buffer_count) {
        for (uint32_t i = 0; i < renderer->mix_count; i++) {
            renderer->mixes[i].input.buffer_count = 0;
        }
        return false;
    }
    if (!durian_mixes_sort(renderer)) {
        update->result = RESULT_INVALID_MIX_ORDER;
        return false;
    }
    return true;
}
