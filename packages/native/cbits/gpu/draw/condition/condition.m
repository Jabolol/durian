#include <string.h>

#include "gpu/command/maxwell.h"
#import "gpu/draw/condition/condition.h"

#define DECISION_COUNT 256

enum mode {
    MODE_NEVER,
    MODE_ALWAYS,
    MODE_NOT_ZERO,
    MODE_EQUAL,
    OVERRIDE_ALWAYS = 1,
    OVERRIDE_NEVER,
};

struct side {
    uint64_t value;
    uint32_t first;
    uint32_t last;
};

struct decision {
    struct side sides[2];
    uint32_t equal;
    uint32_t draw[5];
};

static struct {
    __strong id<MTLComputePipelineState> kernel;
    struct decision wanted;
    struct block decisions;
    uint64_t serial;
    uint32_t counted;
    uint32_t used;
} condition;

void reports_create(void)
{
    condition.kernel = metal_kernel(@"decide_draws");
    counter.results = metal_buffer(
        COUNTER_LIMIT * sizeof(uint64_t), MTLResourceStorageModeShared);
}

static bool find_side(uint64_t address, struct side *side)
{
    const struct action *release = backend_releasing(address);
    *side = (struct side) {0};
    address_read(address, &side->value, sizeof(side->value));
    if (!release) {
        return false;
    }

    side->value = release->timestamp
        ? release->payload
        : (side->value >> 32 << 32) + release->payload;
    side->first = release->first;
    side->last = release->last;
    return true;
}

enum verdict condition_check(const uint32_t *registers)
{
    uint32_t override = registers[THREED_CONDITION_OVERRIDE] & 3;
    uint32_t mode = registers[THREED_CONDITION_MODE] & 7;
    if (override == OVERRIDE_ALWAYS || mode == MODE_ALWAYS) {
        return VERDICT_DRAWN;
    }
    if (override == OVERRIDE_NEVER || mode == MODE_NEVER) {
        return VERDICT_SKIPPED;
    }

    uint64_t address = pointer_at(registers + THREED_CONDITION_HIGH);
    struct decision *wanted = &condition.wanted;
    memset(wanted, 0, sizeof(*wanted));
    wanted->equal = mode == MODE_EQUAL;
    bool pending = find_side(address, &wanted->sides[0]);
    if (mode != MODE_NOT_ZERO) {
        pending |= find_side(address + 16, &wanted->sides[1]);
    }
    if (pending) {
        return VERDICT_LATER;
    }

    bool equal = wanted->sides[0].value == wanted->sides[1].value;
    return equal == wanted->equal ? VERDICT_DRAWN : VERDICT_SKIPPED;
}

static void decide(void)
{
    uint64_t size = DECISION_COUNT * sizeof(struct decision);
    metal_reserve_upload(size + sizeof(uint32_t));
    condition.decisions = metal_upload(size, 16);
    memset(condition.decisions.bytes, 0, size);
    metal_barrier();
    const uint64_t addresses[] = {
        counter.results.gpuAddress, condition.decisions.address};
    const uint32_t counters = COUNTER_LIMIT;
    metal_dispatch(condition.kernel, addresses, 2, &counters, sizeof(counters),
        MTLSizeMake(DECISION_COUNT, 1, 1));
    condition.serial = metal.serial;
    condition.counted = counter.slot;
    condition.used = 0;
}

static bool is_counted(const struct side *side)
{
    return side->first == side->last
        || (int32_t) (condition.counted - side->last) >= 0;
}

uint64_t condition_defer(const struct mesh *mesh)
{
    if (condition.serial != metal.serial || condition.used == DECISION_COUNT
        || !is_counted(&condition.wanted.sides[0])
        || !is_counted(&condition.wanted.sides[1])) {
        decide();
    }

    bool indexed = mesh->index_count;
    uint32_t vertex = (uint32_t) mesh->base_vertex;
    uint64_t offset = condition.used++ * sizeof(struct decision);
    struct decision *decision =
        (struct decision *) (condition.decisions.bytes + offset);
    *decision = condition.wanted;
    decision->draw[0] = indexed ? mesh->index_count : mesh->count;
    decision->draw[1] = mesh->instances;
    decision->draw[2] = indexed ? 0 : mesh->first;
    decision->draw[3] = indexed ? vertex : mesh->base_instance;
    decision->draw[4] = mesh->base_instance;
    return condition.decisions.address + offset
        + offsetof(struct decision, draw);
}
