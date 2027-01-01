#include <string.h>

#include "gpu/draw/state.h"

#define INLINE_INDEX_LIMIT 0x10000
#define INSTANCE_SAME      2

struct threed threed;

static struct {
    uint32_t instance;
    uint32_t count;
    uint32_t indices[INLINE_INDEX_LIMIT];
} given;

void threed_activate(struct channel *channel)
{
    threed_flush();
    threed.channel = channel;
    threed.dirty = UINT32_MAX;
}

void threed_flush(void)
{
    if (!threed.pending.instances) {
        return;
    }

    struct draw draw = threed.pending;
    threed.pending.instances = 0;
    draw_run(threed.channel, &draw);
    if (draw.indices) {
        given.count = 0;
    }
}

static void enqueue(const uint32_t *registers, struct draw draw)
{
    draw.base_vertex = draw.index_bytes ? registers[THREED_BASE_VERTEX] : 0;
    draw.base_instance = registers[THREED_BASE_INSTANCE];
    draw.instance = given.instance;
    draw.instances = 1;
    if (!draw.count) {
        return;
    }

    struct draw next = threed.pending;
    next.instance += next.instances;
    next.instances = threed.pending.instances != 0;
    if (!memcmp(&draw, &next, sizeof(draw))) {
        threed.pending.instances++;
        return;
    }

    threed_flush();
    threed.pending = draw;
}

static void draw_given(const uint32_t *registers)
{
    if (!given.count) {
        return;
    }

    enqueue(registers,
        (struct draw) {
            .topology = registers[THREED_BEGIN] & 0xffff,
            .count = given.count,
            .index_bytes = sizeof(given.indices[0]),
            .indices = given.indices,
        });
    threed_flush();
}

static void choose_instance(uint32_t identity)
{
    if (identity < INSTANCE_SAME) {
        given.instance = identity ? given.instance + 1 : 0;
    }
}

static void draw_packed(
    const uint32_t *registers, uint32_t value, uint32_t bytes, bool next)
{
    choose_instance(next);
    enqueue(registers,
        (struct draw) {
            .topology = bits(value, 28, 4),
            .first = bits(value, 0, 16),
            .count = bits(value, 16, 12),
            .index_bytes = bytes,
        });
}

static void add_indices(uint32_t value, uint32_t width)
{
    for (uint32_t shift = 0; shift < 32; shift += width) {
        if (given.count < INLINE_INDEX_LIMIT) {
            given.indices[given.count++] = bits(value, shift, width);
        }
    }
}

bool method_draw(const uint32_t *registers, uint32_t method, uint32_t value)
{
    uint32_t packed = method - THREED_DRAW_INDEX32_FIRST;
    struct draw draw = {
        .topology = registers[THREED_BEGIN] & 0xffff, .count = value};
    switch (method) {
        case THREED_VERTEX_COUNT:
            draw.first = registers[THREED_VERTEX_FIRST];
            enqueue(registers, draw);
            break;
        case THREED_INDEX_COUNT:
            draw.first = registers[THREED_INDEX_FIRST];
            draw.index_bytes = 1u << (registers[THREED_INDEX_SIZE] & 3);
            enqueue(registers, draw);
            break;
        case THREED_DRAW_ARRAY_FIRST:
        case THREED_DRAW_ARRAY_NEXT:
            draw_packed(registers, value, 0, method == THREED_DRAW_ARRAY_NEXT);
            break;
        case THREED_DRAW_INDEX32_FIRST ... THREED_DRAW_INDEX8_NEXT:
            draw_packed(registers, value, 4u >> packed % 3, packed >= 3);
            break;
        case THREED_INLINE_INDEX: add_indices(value, 32); break;
        case THREED_INLINE_INDEX_2X16: add_indices(value, 16); break;
        case THREED_INLINE_INDEX_4X8: add_indices(value, 8); break;
        case THREED_BEGIN: choose_instance(bits(value, 26, 2)); break;
        case THREED_END: draw_given(registers); break;
        default: return false;
    }

    return true;
}
