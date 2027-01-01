#include "audio/render/renderer.h"
#include "durian/host/host.h"

#define PERFORMANCE_MAGIC 0x46524550u

struct layout {
    size_t header;
    size_t record;
};

static const struct layout layouts[] = {{0x18, 0x10}, {0x30, 0x18}};

size_t durian_performance_frame_size(uint32_t revision, uint32_t entries)
{
    struct layout layout = layouts[revision >= WIDE_RECORD_REVISION];
    return layout.header + (entries + PERFORMANCE_DETAILS) * layout.record;
}

uint64_t durian_performance_start(const struct durian_renderer *renderer)
{
    return renderer->performance.frame_count ? durian_host_time() : 0;
}

void durian_performance_begin(struct durian_renderer *renderer)
{
    struct performance *performance = &renderer->performance;
    if (performance->frame_count) {
        performance->frames[performance->write].header =
            (struct performance_header) {
                .magic = PERFORMANCE_MAGIC,
                .start = durian_performance_start(renderer),
                .index = performance->index++,
            };
    }
}

void durian_performance_record(struct durian_renderer *renderer,
    enum performance_type type, enum performance_detail detail,
    uint32_t node_id, uint64_t start)
{
    struct performance *performance = &renderer->performance;
    if (!performance->frame_count
        || (detail && node_id != performance->target_node)) {
        return;
    }
    struct performance_frame *frame = &performance->frames[performance->write];
    struct performance_header *header = &frame->header;
    bool detailed = detail != DETAIL_NONE;
    if (header->counts[detailed] >= performance->limits[detailed]) {
        return;
    }
    uint64_t elapsed = durian_performance_start(renderer) - start;
    struct performance_record record = {
        .node_id = node_id,
        .start = (uint32_t) ((start - header->start) / 1000),
        .duration = (uint32_t) (elapsed / 1000) + 1,
        .types = {detailed ? detail : type, detailed ? type : 0},
    };
    frame->records[detailed][header->counts[detailed]++] = record;
    header->total_time += detailed ? 0 : record.duration;
}

static void step(const struct performance *performance, uint32_t *position)
{
    *position = (*position + 1) % performance->frame_count;
}

void durian_performance_end(struct durian_renderer *renderer)
{
    struct performance *performance = &renderer->performance;
    if (!performance->frame_count) {
        return;
    }
    step(performance, &performance->write);
    if (performance->write == performance->read) {
        step(performance, &performance->read);
    }
}

static size_t write_frame(
    struct performance_frame *frame, struct layout layout, uint8_t *out)
{
    struct performance_header *header = &frame->header;
    size_t used = layout.header;
    for (uint32_t kind = 0; kind < 2; kind++) {
        for (uint32_t i = 0; i < header->counts[kind]; i++) {
            memcpy(out + used, &frame->records[kind][i], layout.record);
            used += layout.record;
        }
    }
    header->next_offset = (uint32_t) used;
    memcpy(out, header, layout.header);
    return used;
}

uint32_t durian_performance_read(
    struct durian_renderer *renderer, uint8_t *out, size_t size)
{
    struct performance *performance = &renderer->performance;
    struct layout layout = layouts[renderer->revision >= WIDE_RECORD_REVISION];
    size_t used = 0;
    while (out && performance->read != performance->write) {
        struct performance_frame *frame =
            &performance->frames[performance->read];
        size_t records = frame->header.counts[0] + frame->header.counts[1];
        if (size - used < records * layout.record + 2 * layout.header) {
            break;
        }
        used += write_frame(frame, layout, out + used);
        step(performance, &performance->read);
    }
    if (used) {
        memset(out + used, 0, layout.header);
    }
    return (uint32_t) used;
}
