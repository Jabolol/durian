#pragma once

#include "gpu/gpu.h"

struct side {
    uint64_t address;
    uint64_t slice;
    uint32_t pitch;
    uint32_t tiled;
    uint32_t host;
    uint32_t block_height;
    uint32_t block_depth;
    uint32_t gobs;
    uint32_t x;
    uint32_t y;
    uint32_t z;
    uint32_t padding;
};

struct transfer {
    struct side source;
    struct side target;
    uint32_t unit;
    uint32_t component_bytes;
    uint32_t source_components;
    uint32_t target_components;
    uint32_t map;
    uint32_t constants[2];
    uint32_t padding;
};

struct side side_tiled(
    uint64_t address, const uint32_t *shape, uint32_t scale);
void transfer_run(struct transfer *transfer, uint32_t line_elements,
    uint32_t lines, bool remapped);
