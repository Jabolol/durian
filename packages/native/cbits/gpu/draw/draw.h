#pragma once

#include <string.h>

#import "gpu/shader/pipeline.h"
#import "gpu/texture/binding.h"

#define UPLOAD_ROOM 0x400000ull
#define ROLE_COUNT  2

struct drawing {
    struct bound bounds[ROLE_COUNT];
    struct module_key key;
    struct module *base;
    struct module *wanted;
    struct module *module;
    struct pipeline *pipeline;
    bool points;
    uint64_t epoch;
};

struct depth_key {
    uint32_t depth;
    uint32_t masks;
    uint32_t front[4];
    uint32_t back[4];
};

extern struct drawing drawing;

static inline float real(uint32_t value)
{
    float result;
    memcpy(&result, &value, sizeof(result));
    return result;
}

static inline uint32_t compare_function(uint32_t value)
{
    return (value >= 0x200 ? value : value - 1) & 7;
}

static inline bool clamps_depth(const uint32_t *registers)
{
    return (registers[THREED_VIEWPORT_CLIP_CONTROL] & 0x18) == 0x18;
}

bool shaders_choose(const struct channel *channel, bool points);
bool stages_bind_textures(
    const struct channel *channel, const struct module *module);
void stages_bind(const struct channel *channel);

bool view_update(const uint32_t *registers);
uint64_t view_support(void);
id<MTLDepthStencilState> depth_state(const struct depth_key *key);
void depth_apply(const uint32_t *registers);
void state_apply(const uint32_t *registers);

uint64_t constant_address(
    const struct constant_binding *binding, uint32_t size);
void bind_constants(struct bound *bound,
    const struct durian_shader_function *function,
    const struct constant_binding *constants);
void vertices_bind(const uint32_t *registers);
bool indices_choose(
    const uint32_t *registers, const struct draw *draw, struct mesh *mesh);
