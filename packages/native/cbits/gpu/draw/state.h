#pragma once

#include "gpu/command/maxwell.h"
#include "gpu/gpu.h"

#define TARGET_COUNT        8
#define ATTRIBUTE_COUNT     32
#define VERTEX_BUFFER_COUNT 16

enum group {
    GROUP_PLAIN,
    GROUP_PROGRAM = 1 << 0,
    GROUP_ENVIRONMENT = 1 << 1,
    GROUP_VERTEX = 1 << 2,
    GROUP_TARGET = 1 << 3,
    GROUP_BLEND = 1 << 4,
    GROUP_BLEND_COLOR = 1 << 5,
    GROUP_VIEWPORT = 1 << 6,
    GROUP_SCISSOR = 1 << 7,
    GROUP_DEPTH = 1 << 8,
    GROUP_STENCIL_REFERENCE = 1 << 9,
    GROUP_RASTER = 1 << 10,
    GROUP_FLUSH = 1 << 11,
    GROUP_ACTION = 1 << 12,
};

enum topology {
    TOPOLOGY_POINTS,
    TOPOLOGY_LINES,
    TOPOLOGY_LINE_LOOP,
    TOPOLOGY_LINE_STRIP,
    TOPOLOGY_TRIANGLES,
    TOPOLOGY_TRIANGLE_STRIP,
    TOPOLOGY_TRIANGLE_FAN,
    TOPOLOGY_QUADS,
    TOPOLOGY_QUAD_STRIP,
    TOPOLOGY_POLYGON,
};

struct draw {
    enum topology topology;
    uint32_t first;
    uint32_t count;
    uint32_t index_bytes;
    uint32_t base_vertex;
    uint32_t base_instance;
    uint32_t instance;
    uint32_t instances;
    const uint32_t *indices;
};

struct threed {
    uint32_t dirty;
    struct channel *channel;
    struct draw pending;
};

extern struct threed threed;
extern uint16_t register_groups[REGISTER_COUNT];

static inline bool is_dirty(uint32_t groups)
{
    return threed.dirty & groups;
}

void threed_create(void);
void threed_reset(struct channel *channel);
void threed_activate(struct channel *channel);
void threed_flush(void);
void threed_write(struct channel *channel, uint32_t method, uint32_t value);
void threed_write_many(struct channel *channel, uint32_t method,
    const uint32_t *values, uint32_t count);

bool method_draw(const uint32_t *registers, uint32_t method, uint32_t value);
void constants_bind(struct channel *channel, uint32_t stage, uint32_t value);
void constants_write(
    struct channel *channel, const uint32_t *values, uint32_t count);
void draw_run(const struct channel *channel, const struct draw *draw);
void clear_run(const uint32_t *registers, uint32_t value);
uint64_t report_sum(uint32_t first, uint32_t last);
