#pragma once

#include "audio/render/format.h"

enum { PERFORMANCE_DETAILS = 100 };

enum performance_type {
    PERFORMANCE_VOICE = 1,
    PERFORMANCE_SUB_MIX = 2,
    PERFORMANCE_FINAL_MIX = 3,
    PERFORMANCE_SINK = 4,
};

enum performance_detail {
    DETAIL_NONE = 0,
    DETAIL_PCM16 = 1,
    DETAIL_ADPCM = 2,
    DETAIL_BIQUAD = 4,
    DETAIL_MIX = 5,
    DETAIL_DELAY = 6,
    DETAIL_AUX = 7,
    DETAIL_REVERB = 8,
    DETAIL_FIELD = 9,
    DETAIL_FLOAT = 10,
    DETAIL_LIMITER = 11,
    DETAIL_CAPTURE = 12,
    DETAIL_COMPRESSOR = 13,
};

struct PACKED performance_header {
    uint32_t magic;
    uint32_t counts[2];
    uint32_t next_offset;
    uint32_t total_time;
    uint32_t reserved0;
    uint64_t start;
    uint32_t index;
    uint32_t reserved1[3];
};

struct PACKED performance_record {
    uint32_t node_id;
    uint32_t start;
    uint32_t duration;
    uint8_t types[2];
    uint8_t reserved[10];
};

struct performance_frame {
    struct performance_header header;
    struct performance_record *records[2];
};

struct performance {
    struct performance_frame *frames;
    uint32_t frame_count;
    uint32_t limits[2];
    uint32_t write;
    uint32_t read;
    uint32_t index;
    uint32_t target_node;
};

size_t durian_performance_frame_size(uint32_t revision, uint32_t entries);

void durian_performance_begin(struct durian_renderer *renderer);

uint64_t durian_performance_start(const struct durian_renderer *renderer);

void durian_performance_record(struct durian_renderer *renderer,
    enum performance_type type, enum performance_detail detail,
    uint32_t node_id, uint64_t start);

void durian_performance_end(struct durian_renderer *renderer);

uint32_t durian_performance_read(
    struct durian_renderer *renderer, uint8_t *out, size_t size);
