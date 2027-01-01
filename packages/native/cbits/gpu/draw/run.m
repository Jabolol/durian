#import "gpu/draw/condition/condition.h"
#import "gpu/draw/draw.h"

#define CULL_BOTH 0x408

struct drawing drawing = {.bounds[ROLE_FRAGMENT].table = TABLE_PIXEL};

static bool is_drawable(const uint32_t *registers, const struct draw *draw)
{
    if (draw->topology > TOPOLOGY_POLYGON) {
        gpu_report("topology %u is not supported", draw->topology);
        return false;
    }

    bool culled = registers[THREED_CULL] & 1
        && registers[THREED_CULL_FACE] == CULL_BOTH
        && draw->topology >= TOPOLOGY_TRIANGLES;
    return registers[THREED_RASTER_ENABLE] & 1 && !culled;
}

static bool prepare(
    const struct channel *channel, const struct draw *draw, struct mesh *mesh)
{
    const uint32_t *registers = channel->registers[ENGINE_THREED];
    if (!shaders_choose(channel, draw->topology == TOPOLOGY_POINTS)) {
        return false;
    }

    metal_reserve_upload(UPLOAD_ROOM);
    report_reserve();
    if (drawing.epoch != metal.epoch) {
        threed.dirty |= GROUP_VERTEX;
    }
    if (!view_update(registers)) {
        return false;
    }

    vertices_bind(registers);
    stages_bind(channel);
    return indices_choose(registers, draw, mesh);
}

static struct mesh describe(const struct draw *draw)
{
    static const uint8_t primitives[] = {
        [TOPOLOGY_POINTS] = MTLPrimitiveTypePoint,
        [TOPOLOGY_LINES] = MTLPrimitiveTypeLine,
        [TOPOLOGY_LINE_LOOP] = MTLPrimitiveTypeLineStrip,
        [TOPOLOGY_LINE_STRIP] = MTLPrimitiveTypeLineStrip,
        [TOPOLOGY_TRIANGLES] = MTLPrimitiveTypeTriangle,
        [TOPOLOGY_TRIANGLE_STRIP] = MTLPrimitiveTypeTriangleStrip,
        [TOPOLOGY_TRIANGLE_FAN... TOPOLOGY_POLYGON] = MTLPrimitiveTypeTriangle,
    };
    return (struct mesh) {
        .first = draw->first,
        .count = draw->count,
        .instances = draw->instances,
        .base_instance = draw->base_instance + draw->instance,
        .base_vertex =
            (int32_t) (draw->index_bytes ? draw->base_vertex : draw->first),
        .primitive = primitives[draw->topology],
    };
}

static bool assemble(const struct channel *channel, const struct draw *draw,
    bool deferred, struct mesh *mesh)
{
    uint64_t serial;
    do {
        serial = metal.serial;
        *mesh = describe(draw);
        if (!prepare(channel, draw, mesh)) {
            return false;
        }

        if (deferred) {
            mesh->arguments = condition_defer(mesh);
        }
        if (pass_open()) {
            threed.dirty = UINT32_MAX;
        }
    } while (serial != metal.serial);

    return true;
}

static void run(const struct channel *channel, const struct draw *draw)
{
    const uint32_t *registers = channel->registers[ENGINE_THREED];
    if (!is_drawable(registers, draw)) {
        return;
    }

    struct mesh mesh;
    enum verdict verdict = condition_check(registers);
    if (verdict == VERDICT_SKIPPED
        || !assemble(channel, draw, verdict == VERDICT_LATER, &mesh)) {
        return;
    }

    state_apply(registers);
    if (drawing.module->translation.functions[ROLE_VERTEX]->texture_count) {
        pass_follow();
    }
    pass_count(registers[THREED_COUNT_SAMPLES] & 1);
    packet_next(ORDER_DRAW)->mesh = mesh;

    threed.dirty = 0;
    drawing.epoch = metal.epoch;
}

void draw_run(const struct channel *channel, const struct draw *draw)
{
    @autoreleasepool {
        run(channel, draw);
    }
}
