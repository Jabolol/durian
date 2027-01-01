#import "gpu/draw/draw.h"
#import "gpu/texture/format.h"

static uint64_t vertex_address(
    const uint32_t *registers, uint32_t index, uint64_t empty)
{
    uint64_t address =
        pointer_at(registers + THREED_VERTEX_BUFFER + 4 * index + 1);
    uint64_t end = pointer_at(registers + THREED_VERTEX_LIMIT + 2 * index) + 1;
    uint64_t size = end > address ? end - address : 0;
    struct span span = address_span(address, size);
    if (!span.size) {
        return empty;
    }
    if (span.size < size && size <= UPLOAD_ROOM / 4) {
        struct block block = metal_upload(size, 16);
        address_read(address, block.bytes, size);
        return block.address;
    }

    return metal.ram_base + span.offset;
}

static struct fetch describe_fetch(
    const uint32_t *registers, uint32_t index, uint64_t empty)
{
    uint32_t attribute = registers[THREED_ATTRIBUTE + index];
    uint32_t buffer = attribute & 0x1f;
    const uint32_t *layout = registers + THREED_VERTEX_BUFFER + 4 * buffer;
    struct fetch fetch = format_fetch(attribute);
    fetch.offset = empty - metal.ram_base;
    if (bits(attribute, 6, 1) || buffer >= VERTEX_BUFFER_COUNT
        || !bits(layout[0], 12, 1)) {
        return fetch;
    }

    uint64_t start = vertex_address(registers, buffer, empty);
    bool instanced = registers[THREED_VERTEX_INSTANCED + buffer] & 1;
    fetch.divisor = instanced ? layout[3] : 0;
    if (start != empty) {
        fetch.offset = start + bits(attribute, 7, 14) - metal.ram_base;
        fetch.stride = instanced && !fetch.divisor ? 0 : layout[0] & 0xfff;
    }

    return fetch;
}

static void bind_fetches(const uint32_t *registers, uint64_t empty)
{
    const struct durian_shader_function *function =
        drawing.module->translation.functions[ROLE_VERTEX];
    struct block block =
        metal_upload(ATTRIBUTE_COUNT * sizeof(struct fetch), 16);
    struct fetch *fetches = (struct fetch *) block.bytes;
    for (uint32_t rest = function->attributes; rest; rest &= rest - 1) {
        uint32_t index = (uint32_t) __builtin_ctz(rest);
        fetches[index] = describe_fetch(registers, index, empty);
    }
    bound_address(&drawing.bounds[ROLE_VERTEX],
        function->helpers[HELPER_VERTICES], block.address);
}

static void bind_buffers(const uint32_t *registers, uint64_t empty)
{
    stream_address(TABLE_VERTEX, EMPTY_VERTEX_BUFFER, empty);
    for (uint32_t rest = drawing.pipeline->key.enabled; rest;
        rest &= rest - 1) {
        uint32_t index = (uint32_t) __builtin_ctz(rest);
        uint64_t address = vertex_address(registers, index, empty);
        uint32_t slot = FIRST_VERTEX_BUFFER - index;
        uint32_t stride = registers[THREED_VERTEX_BUFFER + 4 * index] & 0xfff;
        if (stride) {
            packet_slot(ORDER_VERTICES, TABLE_VERTEX, slot)->segment =
                (struct segment) {address, stride};
        } else {
            stream_address(TABLE_VERTEX, slot, address);
        }
    }
}

void vertices_bind(const uint32_t *registers)
{
    if (!is_dirty(GROUP_VERTEX)) {
        return;
    }

    uint64_t empty = constant_address(&(struct constant_binding) {0}, 16);
    if (drawing.module->paired) {
        bind_fetches(registers, empty);
    } else {
        bind_buffers(registers, empty);
    }
}
