#pragma once

#include <string.h>

#include "audio/render/format.h"
#include "audio/signal/signal.h"

enum {
    FINAL_MIX = 0,
    UNUSED_MIX = 0x7FFFFFFF,
};

#define NO_DESTINATION 0xFFFFFFFFu

struct levels {
    float current[MIX_VOLUMES];
    float previous[MIX_VOLUMES];
};

struct destination {
    struct levels levels;
    uint32_t mix_id;
    uint32_t next;
    bool used;
    bool mixed;
    struct biquad biquads[BIQUADS];
    struct filter filter;
};

struct PACKED mix_input {
    float volume;
    uint32_t sample_rate;
    uint32_t buffer_count;
    uint8_t used;
    uint8_t dirty;
    uint16_t reserved0;
    uint32_t mix_id;
    uint32_t effect_count;
    uint32_t node_id;
    uint32_t reserved1[2];
    float volumes[MIX_VOLUMES][MIX_VOLUMES];
    uint32_t destination_mix;
    uint32_t destination_splitter;
    uint32_t reserved2;
};

struct mix {
    struct mix_input input;
    uint32_t buffer_offset;
};

static inline void levels_settle(struct levels *levels)
{
    memcpy(levels->previous, levels->current, sizeof(levels->current));
}

bool durian_mixes_sort(struct durian_renderer *renderer);

void durian_mix_render(struct durian_renderer *renderer, uint32_t id);

float *durian_mix_buffer(
    struct durian_renderer *renderer, const struct mix *mix, uint32_t index);

struct destination *durian_splitter_destination(
    struct durian_renderer *renderer, uint32_t splitter, uint32_t index);
