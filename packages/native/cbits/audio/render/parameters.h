#pragma once

#include "audio/render/format.h"

#define REVISION_MAGIC 0x30564552u

struct PACKED parameters {
    uint32_t sample_rate;
    uint32_t sample_count;
    uint32_t mix_buffer_count;
    uint32_t sub_mix_count;
    uint32_t voice_count;
    uint32_t sink_count;
    uint32_t effect_count;
    uint32_t performance_frame_count;
    uint32_t options;
    uint32_t splitter_count;
    uint32_t destination_count;
    uint32_t reserved;
    uint32_t revision;
};

static inline uint32_t revision_of(const struct parameters *parameters)
{
    return (parameters->revision - REVISION_MAGIC) >> 24;
}

static inline uint32_t entries_of(const struct parameters *parameters)
{
    return parameters->voice_count + parameters->effect_count
        + parameters->sub_mix_count + parameters->sink_count + 1;
}
