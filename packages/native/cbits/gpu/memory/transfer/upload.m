#include <string.h>

#include "gpu/command/maxwell.h"
#include "gpu/memory/transfer/transfer.h"
#import "gpu/metal/metal.h"

#define UPLOAD_FLAT    1
#define UPLOAD_RELEASE 2

void upload_launch(
    struct channel *channel, enum engine engine, uint32_t launch)
{
    const uint32_t *registers = channel->registers[engine];
    struct upload *upload = &channel->uploads[engine];
    upload->launch = launch;
    upload->filled = 0;
    upload->size = (uint32_t) align_up(registers[UPLOAD_LINE], 4)
        * registers[UPLOAD_LINES];
    if (!upload->size) {
        return;
    }

    struct block block = metal_upload(upload->size, 16);
    upload->bytes = block.bytes;
    upload->address = block.address;
}

static void finish(const struct upload *upload, const uint32_t *registers)
{
    uint32_t line = registers[UPLOAD_LINE];
    uint64_t address = pointer_at(registers + UPLOAD_ADDRESS_HIGH);
    struct transfer transfer = {
        .source = {.address = upload->address,
            .pitch = (uint32_t) align_up(line, 4),
            .host = 1},
        .target = {.address = address, .pitch = registers[UPLOAD_PITCH]},
        .component_bytes = 1,
        .source_components = 1,
        .target_components = 1,
    };
    if (!(upload->launch & UPLOAD_FLAT)) {
        transfer.target = side_tiled(address, registers + UPLOAD_BLOCK, 1);
        transfer.target.x = registers[UPLOAD_X];
        transfer.target.y = registers[UPLOAD_Y];
    }
    transfer_run(&transfer, line, registers[UPLOAD_LINES], false);

    if (bits(upload->launch, 4, 2) == UPLOAD_RELEASE) {
        semaphore_release(pointer_at(registers + UPLOAD_SEMAPHORE_HIGH),
            registers[UPLOAD_SEMAPHORE_PAYLOAD], !bits(upload->launch, 12, 1));
    }
}

void upload_words(struct channel *channel, enum engine engine,
    const uint32_t *words, uint32_t count)
{
    struct upload *upload = &channel->uploads[engine];
    uint32_t size = smaller(count * 4, upload->size - upload->filled);
    if (!size) {
        return;
    }

    memcpy(upload->bytes + upload->filled, words, size);
    upload->filled += size;
    if (upload->filled == upload->size) {
        finish(upload, channel->registers[engine]);
    }
}
