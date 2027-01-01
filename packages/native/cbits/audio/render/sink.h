#pragma once

#include "audio/render/format.h"
#include "audio/signal/signal.h"

enum { DOWNMIX_GAINS = 4 };

enum sink_type {
    SINK_DEVICE = 1,
    SINK_CIRCULAR = 2,
};

struct PACKED device_sink {
    char name[256];
    uint32_t input_count;
    uint8_t inputs[CHANNELS];
    uint8_t reserved;
    uint8_t downmix_enabled;
    float downmix[DOWNMIX_GAINS];
};

struct PACKED circular_sink {
    uint64_t address;
    uint32_t size;
    uint32_t input_count;
    uint32_t reserved[3];
    uint8_t inputs[CHANNELS];
};

struct PACKED sink_input {
    uint8_t type;
    uint8_t used;
    uint16_t reserved0;
    uint32_t node_id;
    uint64_t reserved1[3];
    union {
        struct device_sink device;
        struct circular_sink circular;
        uint8_t bytes[0x120];
    };
};

struct sink {
    struct sink_input input;
    uint32_t offset;
    uint32_t written;
    uint32_t last_written;
    float upsampler[SAMPLE_CHANNELS][UPSAMPLER_HISTORY];
};

void durian_sink_render(struct durian_renderer *renderer, struct sink *sink);
