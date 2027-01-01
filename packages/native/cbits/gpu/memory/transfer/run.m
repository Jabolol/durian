#include "durian/kernel/memory.h"
#include "gpu/memory/transfer/transfer.h"
#import "gpu/texture/texture.h"

#define GOB_BYTES 512ull

static struct {
    __strong id<MTLComputePipelineState> units;
    __strong id<MTLComputePipelineState> components;
} kernels;

void transfers_create(void)
{
    kernels.units = metal_kernel(@"transfer_units");
    kernels.components = metal_kernel(@"transfer_components");
}

struct side side_tiled(uint64_t address, const uint32_t *shape, uint32_t scale)
{
    struct side side = {
        .address = address,
        .tiled = 1,
        .block_height = bits(shape[0], 4, 4),
        .block_depth = bits(shape[0], 8, 4),
        .gobs = (uint32_t) align_up(shape[1] * scale, 64) / 64,
        .z = shape[4],
    };
    uint64_t rows = align_up(shape[2], 8ull << side.block_height) / 8;
    side.slice = (GOB_BYTES * side.gobs * rows) << side.block_depth;

    return side;
}

static struct span flush(
    const struct side *side, uint32_t line, uint32_t lines)
{
    uint64_t address = side->address;
    struct span span = {0};
    if (side->tiled) {
        address += (side->z >> side->block_depth) * side->slice;
        span.size = side->slice;
    } else {
        address += (uint64_t) side->y * side->pitch + side->x;
        span.size = (uint64_t) side->pitch * (lines - 1) + line;
    }
    if (side->host || !address_offset(address, &span.offset)) {
        span.size = 0;
    }
    if (span.size) {
        textures_flush(span.offset, span.size);
    }

    return span;
}

static uint32_t unit_for(const struct transfer *transfer, uint32_t line)
{
    const struct side *source = &transfer->source;
    const struct side *target = &transfer->target;
    uint64_t mixed = source->address | target->address | source->pitch
        | target->pitch | source->x | target->x | line;
    return mixed % 16 == 0 ? 16 : mixed % 4 == 0 ? 4 : 1;
}

void transfer_run(struct transfer *transfer, uint32_t line_elements,
    uint32_t lines, bool remapped)
{
    if (!line_elements || !lines) {
        return;
    }

    uint32_t line = line_elements * transfer->component_bytes;
    pass_end();
    flush(&transfer->source, line * transfer->source_components, lines);
    struct span written =
        flush(&transfer->target, line * transfer->target_components, lines);
    if (written.size) {
        textures_invalidate(written.offset, written.size);
    }

    transfer->unit = remapped ? 1 : unit_for(transfer, line_elements);
    const uint64_t addresses[] = {metal.pages_address, metal.ram_base};
    metal_barrier();
    metal_dispatch(remapped ? kernels.components : kernels.units, addresses, 2,
        transfer, sizeof(*transfer),
        MTLSizeMake(line_elements / transfer->unit, lines, 1));
    metal_barrier();
    if (written.size) {
        metal_ram_written(written.offset, written.size);
        durian_memory_touch(written.offset, written.size);
    }
}
