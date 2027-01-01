#pragma once

#import "gpu/metal/metal.h"
#import "gpu/shader/program.h"

struct bound {
    enum table table;
    uint64_t addresses[BUFFER_SLOTS];
    uint32_t sizes[BUFFER_SLOTS];
    MTLResourceID textures[DURIAN_SHADER_TEXTURES];
    MTLResourceID samplers[DURIAN_SHADER_TEXTURES];
    uint64_t sampler_address;
    uint64_t epoch;
    uint32_t sampler_count;
    const uint8_t *script;
    uint64_t script_address;
    uint64_t script_epoch;
    bool samplers_changed;
};

void headers_create(void);
void bound_address(struct bound *bound, uint32_t index, uint64_t address);
bool bind_textures(struct bound *bound,
    const struct durian_shader_function *function,
    const struct constant_binding *constants, const uint32_t *registers,
    struct module_key *key);
