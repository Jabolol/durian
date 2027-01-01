#import "gpu/draw/draw.h"

#define QUAD_COUNT 0x10000u

static id<MTLBuffer> quads;

static bool is_expanded(enum topology topology)
{
    const uint32_t expanded = 1u << TOPOLOGY_QUADS | 1u << TOPOLOGY_QUAD_STRIP
        | 1u << TOPOLOGY_TRIANGLE_FAN | 1u << TOPOLOGY_POLYGON
        | 1u << TOPOLOGY_LINE_LOOP;
    return expanded >> topology & 1;
}

static void set(
    struct mesh *mesh, uint64_t address, uint32_t count, MTLIndexType type)
{
    mesh->indices = address;
    mesh->index_count = count;
    mesh->index_bytes = count * (type == MTLIndexTypeUInt16 ? 2 : 4);
    mesh->index_type = (uint8_t) type;
}

static uint32_t expanded_count(const struct draw *draw)
{
    uint32_t count = draw->count;
    switch (draw->topology) {
        case TOPOLOGY_QUADS: return count / 4 * 6;
        case TOPOLOGY_QUAD_STRIP: return count < 4 ? 0 : (count - 2) / 2 * 6;
        case TOPOLOGY_TRIANGLE_FAN:
        case TOPOLOGY_POLYGON: return count < 3 ? 0 : (count - 2) * 3;
        case TOPOLOGY_LINE_LOOP: return count + 1;
        default: return count;
    }
}

static uint32_t expanded_position(const struct draw *draw, uint32_t index)
{
    static const uint8_t quad[6] = {0, 1, 2, 0, 2, 3};
    static const uint8_t strip[6] = {0, 1, 2, 2, 1, 3};
    switch (draw->topology) {
        case TOPOLOGY_QUADS: return index / 6 * 4 + quad[index % 6];
        case TOPOLOGY_QUAD_STRIP: return index / 6 * 2 + strip[index % 6];
        case TOPOLOGY_TRIANGLE_FAN:
        case TOPOLOGY_POLYGON: return index % 3 ? index / 3 + index % 3 : 0;
        case TOPOLOGY_LINE_LOOP: return index % draw->count;
        default: return index;
    }
}

void draws_create(void)
{
    const struct draw draw = {.topology = TOPOLOGY_QUADS};
    quads = metal_buffer(
        QUAD_COUNT * 6ull * sizeof(uint32_t), MTLResourceStorageModeShared);
    uint32_t *indices = quads.contents;
    for (uint32_t i = 0; i < QUAD_COUNT * 6; i++) {
        indices[i] = expanded_position(&draw, i);
    }
}

static uint32_t read_index(
    const struct draw *draw, const uint8_t *bytes, uint32_t position)
{
    switch (draw->index_bytes) {
        case 0: return position;
        case 1: return bytes[position];
        case 2: return ((const uint16_t *) bytes)[position];
        default: return ((const uint32_t *) bytes)[position];
    }
}

static void expand(const uint32_t *registers, const struct draw *draw,
    const uint8_t *bytes, struct mesh *mesh)
{
    bool restarts = draw->index_bytes && registers[THREED_RESTART] & 1;
    uint32_t restart = registers[THREED_RESTART_INDEX];
    uint32_t count = expanded_count(draw);
    struct block block = metal_upload(larger(count, 1) * 4ull, 4);
    uint32_t *out = (uint32_t *) block.bytes;
    for (uint32_t i = 0; i < count; i++) {
        uint32_t index = read_index(draw, bytes, expanded_position(draw, i));
        out[i] = restarts && index == restart ? UINT32_MAX : index;
    }

    set(mesh, block.address, count, MTLIndexTypeUInt32);
}

static void use_buffer(
    const uint32_t *registers, const struct draw *draw, struct mesh *mesh)
{
    uint64_t address = pointer_at(registers + THREED_INDEX_BUFFER)
        + (uint64_t) draw->first * draw->index_bytes;
    uint64_t size = (uint64_t) draw->count * draw->index_bytes;
    struct span span = address_span(address, size);
    if (span.size < size) {
        gpu_report("indices at %#llx are not in one piece", address);
        return;
    }

    bool narrow = draw->index_bytes == 2;
    bool restarts = registers[THREED_RESTART] & 1;
    uint32_t native = narrow ? 0xffff : UINT32_MAX;
    if (draw->index_bytes == 1 || is_expanded(draw->topology)
        || (restarts && registers[THREED_RESTART_INDEX] != native)) {
        backend_settle(span.offset, size);
        expand(registers, draw, span.bytes, mesh);
        return;
    }

    set(mesh, metal.ram_base + span.offset, draw->count,
        narrow ? MTLIndexTypeUInt16 : MTLIndexTypeUInt32);
}

bool indices_choose(
    const uint32_t *registers, const struct draw *draw, struct mesh *mesh)
{
    if (!draw->index_bytes && !is_expanded(draw->topology)) {
        return true;
    }

    uint32_t quad_count = draw->count / 4;
    if (draw->index_bytes && !draw->indices) {
        use_buffer(registers, draw, mesh);
    } else if (!draw->index_bytes && draw->topology == TOPOLOGY_QUADS
        && quad_count <= QUAD_COUNT) {
        set(mesh, quads.gpuAddress, quad_count * 6, MTLIndexTypeUInt32);
    } else {
        expand(registers, draw, (const uint8_t *) draw->indices, mesh);
    }

    return mesh->index_count != 0;
}
