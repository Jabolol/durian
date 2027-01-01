#pragma once

#include "gpu/draw/state.h"
#import "gpu/metal/metal.h"

enum verdict {
    VERDICT_DRAWN,
    VERDICT_SKIPPED,
    VERDICT_LATER,
};

struct counter {
    __strong id<MTLBuffer> results;
    uint32_t slot;
    uint32_t first;
    bool used;
    uint64_t carried;
};

extern struct counter counter;

void report_run(const uint32_t *registers, uint32_t value);
void report_reset(uint32_t kind);
enum verdict condition_check(const uint32_t *registers);
uint64_t condition_defer(const struct mesh *mesh);
