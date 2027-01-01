#pragma once

#include "audio/render/renderer.h"

enum { ERRORS = 10 };

enum result {
    RESULT_OK = 0,
    RESULT_INVALID_UPDATE = (41 << 9) | 153,
    RESULT_INVALID_ADDRESS = (42 << 9) | 153,
    RESULT_INVALID_MIX_ORDER = (43 << 9) | 153,
};

enum section {
    SECTION_BEHAVIOUR,
    SECTION_POOLS,
    SECTION_VOICES,
    SECTION_CHANNELS,
    SECTION_EFFECTS,
    SECTION_MIXES,
    SECTION_SINKS,
    SECTION_PERFORMANCE,
    SECTION_SPLITTERS,
    SECTION_RENDERER,
    SECTIONS,
};

struct PACKED update_header {
    uint32_t revision;
    uint32_t sizes[SECTIONS];
    uint32_t reserved[4];
    uint32_t total_size;
};

struct PACKED error_entry {
    uint32_t code;
    uint32_t reserved;
    uint64_t address;
};

struct PACKED behaviour_output {
    struct error_entry errors[ERRORS];
    uint32_t error_count;
    uint32_t reserved[3];
};

struct stream {
    uint8_t *data;
    size_t size;
    size_t offset;
    size_t section;
    bool failed;
};

struct update {
    struct durian_renderer *renderer;
    enum result result;
    struct stream in;
    struct stream out;
    struct update_header header;
    struct update_header response;
    struct behaviour_output behaviour;
    bool force_mapping;
    void *performance;
    size_t performance_size;
};

void durian_update_read(struct update *update, void *out, size_t size);

void durian_update_skip(struct update *update, size_t size);

void durian_update_write(struct update *update, const void *in, size_t size);

bool durian_section_end(struct update *update, enum section section);

void durian_update_report(
    struct update *update, enum result result, uint64_t address);

bool durian_update_attach(
    struct update *update, uint64_t address, uint64_t size);

void durian_update_biquads(
    struct update *update, struct biquad biquads[BIQUADS]);

bool durian_update_pools(struct update *update);

bool durian_update_channels(struct update *update);

bool durian_update_voices(struct update *update);

bool durian_update_effects(struct update *update);

bool durian_update_splitters(struct update *update);

bool durian_update_mixes(struct update *update);

bool durian_update_sinks(struct update *update);
