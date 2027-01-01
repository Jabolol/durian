#include "audio/render/update/update.h"

enum pool_state {
    POOL_REQUEST_DETACH = 2,
    POOL_DETACHED = 3,
    POOL_REQUEST_ATTACH = 4,
    POOL_ATTACHED = 5,
};

struct PACKED pool_input {
    uint64_t address;
    uint64_t size;
    uint32_t state;
    uint32_t reserved[3];
};

void durian_update_report(
    struct update *update, enum result result, uint64_t address)
{
    struct behaviour_output *behaviour = &update->behaviour;
    if (behaviour->error_count < ERRORS) {
        behaviour->errors[behaviour->error_count++] =
            (struct error_entry) {.code = result, .address = address};
    }
}

bool durian_update_attach(
    struct update *update, uint64_t address, uint64_t size)
{
    const struct durian_renderer *renderer = update->renderer;
    for (uint32_t i = 0; address && i < renderer->pool_count; i++) {
        const struct pool *pool = &renderer->pools[i];
        if (address >= pool->address && size <= pool->size
            && address - pool->address <= pool->size - size) {
            return true;
        }
    }
    durian_update_report(update, RESULT_INVALID_ADDRESS, address);
    return address && update->force_mapping;
}

static uint32_t update_pool(struct pool *pool, const struct pool_input *input)
{
    uint64_t misaligned = (input->address | input->size) & 0xFFF;
    if (!input->address || !input->size || misaligned) {
        return 0;
    }
    if (input->state == POOL_REQUEST_ATTACH) {
        *pool = (struct pool) {input->address, input->size};
        return POOL_ATTACHED;
    }
    if (input->state != POOL_REQUEST_DETACH || pool->address != input->address
        || pool->size != input->size) {
        return 0;
    }
    *pool = (struct pool) {0};
    return POOL_DETACHED;
}

bool durian_update_pools(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    for (uint32_t i = 0; i < renderer->pool_count; i++) {
        struct pool_input input;
        durian_update_read(update, &input, sizeof(input));
        uint32_t output[4] = {update_pool(&renderer->pools[i], &input)};
        durian_update_write(update, output, sizeof(output));
    }
    return durian_section_end(update, SECTION_POOLS);
}
