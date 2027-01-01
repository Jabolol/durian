#pragma once

#import <Metal/Metal.h>

#include "gpu/gpu.h"
#import "gpu/shader/translate.h"

enum helper {
    HELPER_SUPPORT,
    HELPER_SAMPLERS,
    HELPER_RAM,
    HELPER_PAGES,
    HELPER_VERTICES,
};

struct program {
    uint64_t hash;
    uint32_t size;
    uint8_t *code;
};

struct module_key {
    uint32_t programs[DURIAN_SHADER_STAGES];
    struct durian_shader_environment environment;
    uint32_t texture_count;
    struct durian_shader_texture textures[DURIAN_SHADER_TEXTURES];
};

struct module {
    uint64_t hash;
    struct module_key key;
    uint32_t id;
    struct translation translation;
    struct module *joined;
    bool paired;
    const struct half *halves[ROLE_COUNT];
    __strong id<MTLLibrary> vertex;
    __strong id<MTLLibrary> pixel;
    __strong NSOperation *opening;
    __strong id<MTLRenderPipelineState> open;
};

uint32_t program_find(uint64_t address);
const struct program *program_at(uint32_t id);
struct module *module_find(const struct module_key *key);
bool module_translated(const struct module *module);
void module_wait(struct module *module, const struct constant_binding *tables);
struct module *module_joined(struct module *module);
