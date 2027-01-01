#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define PACKED __attribute__((packed))

enum {
    FRAME = 240,
    SAMPLE_CHANNELS = 2,
    MIX_VOLUMES = 24,
    CHANNELS = 6,
    WAVE_BUFFERS = 4,
};

struct durian_renderer;

enum revision {
    SPLITTER_REVISION = 2,
    LOOP_CONTEXT_REVISION = 2,
    LONG_DELAY_REVISION = 3,
    FLUSH_REVISION = 5,
    FRAME_COUNT_REVISION = 5,
    SPLITTER_FIX_REVISION = 5,
    WIDE_RECORD_REVISION = 5,
    BIQUAD_RESET_REVISION = 6,
    MIX_HEADER_REVISION = 7,
    LOOP_RANGE_REVISION = 8,
    EFFECT_RESULT_REVISION = 9,
    CHANNEL_ORDER_REVISION = 11,
    SPLITTER_BIQUAD_REVISION = 12,
    VOLUME_RESET_REVISION = 13,
    FLOAT_BIQUAD_REVISION = 15,
    LAST_REVISION = 15,
};
