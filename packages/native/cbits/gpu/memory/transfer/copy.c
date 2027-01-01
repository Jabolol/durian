#include "gpu/command/maxwell.h"
#include "gpu/memory/transfer/transfer.h"

#define LAUNCH_KIND        3
#define LAUNCH_ONE_WORD    1
#define LAUNCH_FOUR_WORDS  2
#define LAUNCH_SOURCE_FLAT (1u << 7)
#define LAUNCH_TARGET_FLAT (1u << 8)
#define LAUNCH_LINES       (1u << 9)
#define LAUNCH_REMAP       (1u << 10)

static struct side copy_side(uint64_t address, uint32_t pitch,
    const uint32_t *shape, uint32_t scale, bool flat)
{
    if (flat) {
        return (struct side) {.address = address, .pitch = pitch};
    }

    struct side side = side_tiled(address, shape, scale);
    side.x = bits(shape[5], 0, 16) * scale;
    side.y = bits(shape[5], 16, 16);
    return side;
}

static void copy(const uint32_t *registers, uint32_t launch)
{
    struct transfer transfer = {
        .component_bytes = 1, .source_components = 1, .target_components = 1};
    bool remapped = launch & LAUNCH_REMAP;
    if (remapped) {
        uint32_t remap = registers[COPY_REMAP];
        transfer.map = remap & 0x7777;
        transfer.component_bytes = bits(remap, 16, 2) + 1;
        transfer.source_components = bits(remap, 20, 2) + 1;
        transfer.target_components = bits(remap, 24, 2) + 1;
        transfer.constants[0] = registers[COPY_REMAP_CONSTANT];
        transfer.constants[1] = registers[COPY_REMAP_CONSTANT + 1];
    }

    uint32_t size = transfer.component_bytes;
    transfer.source = copy_side(pointer_at(registers + COPY_SOURCE_HIGH),
        registers[COPY_SOURCE_PITCH], registers + COPY_SOURCE_BLOCK,
        size * transfer.source_components, launch & LAUNCH_SOURCE_FLAT);
    transfer.target = copy_side(pointer_at(registers + COPY_TARGET_HIGH),
        registers[COPY_TARGET_PITCH], registers + COPY_TARGET_BLOCK,
        size * transfer.target_components, launch & LAUNCH_TARGET_FLAT);
    uint32_t lines = launch & LAUNCH_LINES ? registers[COPY_LINES] : 1;
    transfer_run(&transfer, registers[COPY_LINE], lines, remapped);
}

void copy_write(struct channel *channel, uint32_t method, uint32_t value)
{
    uint32_t *registers = channel->registers[ENGINE_COPY];
    registers[method] = value;
    if (method != COPY_LAUNCH) {
        return;
    }
    if (value & LAUNCH_KIND) {
        copy(registers, value);
    }

    uint32_t release = bits(value, 3, 2);
    if (release == LAUNCH_ONE_WORD || release == LAUNCH_FOUR_WORDS) {
        semaphore_release(pointer_at(registers + COPY_SEMAPHORE_HIGH),
            registers[COPY_SEMAPHORE_PAYLOAD], release == LAUNCH_FOUR_WORDS);
    }
}
