#include "audio/render/update/update.h"

#define HEADER_MAGIC      0x48444E53u
#define SPLITTER_MAGIC    0x49444E53u
#define DESTINATION_MAGIC 0x44444E53u

struct PACKED splitter_header {
    uint32_t magic;
    int32_t splitter_count;
    int32_t destination_count;
    uint32_t reserved[5];
};

struct PACKED splitter_input {
    uint32_t magic;
    uint32_t id;
    uint32_t sample_rate;
    uint32_t destination_count;
};

struct PACKED destination_head {
    uint32_t magic;
    uint32_t id;
    float volumes[MIX_VOLUMES];
    uint32_t mix_id;
};

struct PACKED destination_tail {
    uint8_t used;
    uint8_t reset_volume;
    uint8_t reserved[2];
};

static bool read_tagged(
    struct update *update, void *out, size_t size, uint32_t magic)
{
    size_t start = update->in.offset;
    durian_update_read(update, out, size);
    if (*(const uint32_t *) out == magic) {
        return true;
    }
    update->in.offset = start;
    return false;
}

static void link_destinations(
    struct update *update, uint32_t *link, uint32_t count)
{
    struct durian_renderer *renderer = update->renderer;
    uint32_t limit = renderer->revision < SPLITTER_FIX_REVISION
        ? renderer->destination_count / renderer->splitter_count
        : count;
    *link = NO_DESTINATION;
    for (uint32_t i = 0; i < count && !update->in.failed; i++) {
        uint32_t id;
        durian_update_read(update, &id, sizeof(id));
        if (i < limit && id < renderer->destination_count) {
            *link = id;
            link = &renderer->destinations[id].next;
            *link = NO_DESTINATION;
        }
    }
}

static void update_splitter(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    struct splitter_input input;
    if (!read_tagged(update, &input, sizeof(input), SPLITTER_MAGIC)) {
        return;
    }
    if (input.id < renderer->splitter_count) {
        link_destinations(
            update, &renderer->splitters[input.id], input.destination_count);
    } else {
        durian_update_skip(update, input.destination_count * sizeof(uint32_t));
    }
    durian_update_skip(update, 3 * sizeof(uint32_t));
}

static void update_destination(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    struct destination_head head;
    struct destination_tail tail;
    struct biquad biquads[BIQUADS] = {0};
    bool has_biquads = renderer->revision >= SPLITTER_BIQUAD_REVISION;
    if (!read_tagged(update, &head, sizeof(head), DESTINATION_MAGIC)) {
        return;
    }
    if (has_biquads) {
        durian_update_biquads(update, biquads);
    }
    durian_update_read(update, &tail, sizeof(tail));
    durian_update_skip(update, has_biquads ? 8 : 0);
    if (head.id >= renderer->destination_count) {
        return;
    }

    struct destination *destination = &renderer->destinations[head.id];
    bool resets = renderer->revision >= VOLUME_RESET_REVISION
        ? tail.reset_volume
        : !destination->used && tail.used;
    destination->mix_id = head.mix_id;
    destination->used = tail.used;
    memcpy(destination->levels.current, head.volumes, sizeof(head.volumes));
    memcpy(destination->biquads, biquads, sizeof(biquads));
    if (resets) {
        levels_settle(&destination->levels);
    }
}

bool durian_update_splitters(struct update *update)
{
    struct stream *in = &update->in;
    if (!update->renderer->splitter_count) {
        return true;
    }
    struct splitter_header header;
    if (!read_tagged(update, &header, sizeof(header), HEADER_MAGIC)) {
        return false;
    }
    for (int32_t i = 0; i < header.splitter_count && !in->failed; i++) {
        update_splitter(update);
    }
    for (int32_t i = 0; i < header.destination_count && !in->failed; i++) {
        update_destination(update);
    }
    durian_update_skip(update, (in->section - in->offset) & 15);
    in->section = in->offset;
    return true;
}
