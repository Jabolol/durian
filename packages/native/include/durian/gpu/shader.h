#pragma once

#include <stdbool.h>
#include <stdint.h>

#define DURIAN_SHADER_STAGES     6
#define DURIAN_SHADER_ATTRIBUTES 32
#define DURIAN_SHADER_TARGETS    8
#define DURIAN_SHADER_CONSTANTS  18
#define DURIAN_SHADER_TEXTURES   64
#define DURIAN_SHADER_HELPERS    5
#define DURIAN_SHADER_UNUSED     0xff

enum durian_shader_kind {
    DURIAN_SHADER_DRAW,
    DURIAN_SHADER_HALF,
};

struct durian_shader_texture {
    uint8_t slot;
    uint8_t sampler_slot;
    uint8_t sampler_bit;
    uint8_t separate;
    uint8_t dimension;
    uint8_t layered;
    uint8_t shadow;
    uint8_t component;
    uint8_t access;
    uint8_t place;
    uint8_t padding[2];
    uint32_t offset;
    uint32_t sampler_offset;
};

struct durian_shader_environment {
    uint8_t attributes[DURIAN_SHADER_ATTRIBUTES];
    uint8_t targets[DURIAN_SHADER_TARGETS];
    uint8_t depth_range;
    uint8_t texture_slot;
    uint8_t points;
    uint8_t alpha_test;
    uint8_t early_tests;
    uint8_t clip_distances;
    uint8_t kind;
};

struct durian_shader_request {
    uint64_t id;
    const uint8_t *stages[DURIAN_SHADER_STAGES];
    const uint8_t *jump_tables;
    const struct durian_shader_texture *textures;
    uint32_t sizes[DURIAN_SHADER_STAGES];
    uint32_t jump_table_size;
    uint32_t texture_count;
    struct durian_shader_environment environment;
};

struct durian_shader_constant {
    uint32_t slot;
    uint32_t size;
};

struct durian_shader_function {
    uint8_t role;
    uint8_t constant_count;
    uint8_t texture_count;
    uint8_t helpers[DURIAN_SHADER_HELPERS];
    uint8_t kind;
    uint8_t targets;
    bool depth;
    bool discards;
    uint32_t attributes;
    uint32_t script_size;
    const uint8_t *script;
    struct durian_shader_constant constants[DURIAN_SHADER_CONSTANTS];
    struct durian_shader_texture textures[DURIAN_SHADER_TEXTURES];
};

void durian_shader_search(uint64_t arrived);

void durian_shader_settle(void);

void durian_shader_next(struct durian_shader_request *request);
void durian_shader_finish(uint64_t id, const uint8_t *bytes, uint32_t size,
    const struct durian_shader_function *functions, uint32_t count);
void durian_shader_fail(
    uint64_t id, const uint8_t *reason, uint32_t size, bool jump_table);
