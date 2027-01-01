#import "gpu/draw/draw.h"
#import "gpu/shader/script.h"

static const struct constant_binding *constants_of(
    const struct channel *channel, enum role role)
{
    return channel->constants[role == ROLE_VERTEX ? 0 : STAGE_COUNT - 1];
}

bool stages_bind_textures(
    const struct channel *channel, const struct module *module)
{
    bool agreed = true;
    for (uint32_t i = 0; i < ROLE_COUNT; i++) {
        const struct durian_shader_function *function =
            module->translation.functions[i];
        if (function) {
            agreed &= bind_textures(&drawing.bounds[i], function,
                constants_of(channel, i), channel->registers[ENGINE_THREED],
                &drawing.key);
        }
    }

    return agreed;
}

static void bind_samplers(
    struct bound *bound, const struct durian_shader_function *function)
{
    if (bound->samplers_changed || bound->epoch != metal.epoch) {
        uint64_t size = function->texture_count * sizeof(MTLResourceID);
        struct block block = metal_upload(size, 16);
        memcpy(block.bytes, bound->samplers, size);
        bound->sampler_address = block.address;
        bound->sampler_count = function->texture_count;
        bound->samplers_changed = false;
        bound->epoch = metal.epoch;
    }
}

static void bind_helpers(
    struct bound *bound, const struct durian_shader_function *function)
{
    const uint8_t *helpers = function->helpers;
    if (helpers[HELPER_SAMPLERS] != DURIAN_SHADER_UNUSED) {
        bind_samplers(bound, function);
    }

    const uint64_t addresses[] = {
        [HELPER_SUPPORT] = view_support(),
        [HELPER_SAMPLERS] = bound->sampler_address,
        [HELPER_RAM] = metal.ram_base,
        [HELPER_PAGES] = metal.pages_address,
    };
    for (uint32_t i = 0; i < HELPER_VERTICES; i++) {
        if (helpers[i] != DURIAN_SHADER_UNUSED) {
            bound_address(bound, helpers[i], addresses[i]);
        }
    }
}

static void bind_script(
    struct bound *bound, const struct durian_shader_function *function)
{
    if (bound->script != function->script
        || bound->script_epoch != metal.epoch) {
        struct block block = metal_upload(function->script_size, 16);
        memcpy(block.bytes, function->script, function->script_size);
        bound->script = function->script;
        bound->script_address = block.address;
        bound->script_epoch = metal.epoch;
    }
    bound_address(bound, SCRIPT_SLOT, bound->script_address);
}

void stages_bind(const struct channel *channel)
{
    for (uint32_t i = 0; i < ROLE_COUNT; i++) {
        const struct durian_shader_function *function =
            drawing.module->translation.functions[i];
        if (function) {
            bind_constants(
                &drawing.bounds[i], function, constants_of(channel, i));
            bind_helpers(&drawing.bounds[i], function);
            if (function->script) {
                bind_script(&drawing.bounds[i], function);
            }
        }
    }
}
