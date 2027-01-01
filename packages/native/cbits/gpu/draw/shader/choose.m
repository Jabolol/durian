#import "gpu/draw/draw.h"

#define PROGRAM_STEP   16
#define VERTEX_STAGE   1
#define TEXTURE_PASSES 3

static uint8_t attribute_kind(uint32_t attribute)
{
    static const uint8_t kinds[8] = {0, 0, 0, 1, 2, 4, 3, 0};
    return bits(attribute, 6, 1) ? 0 : kinds[bits(attribute, 27, 3)];
}

static uint8_t alpha_relation(const uint32_t *registers)
{
    if (!(registers[THREED_ALPHA_TEST] & 1)) {
        return DURIAN_SHADER_UNUSED;
    }

    uint32_t relation = compare_function(registers[THREED_ALPHA_FUNCTION]);
    return (uint8_t) (relation == 7 ? 15 : relation);
}

static void find_programs(const uint32_t *registers, uint32_t *programs)
{
    uint64_t base = pointer_at(registers + THREED_PROGRAM_HIGH);
    for (uint32_t i = 0; i < DURIAN_SHADER_STAGES; i++) {
        const uint32_t *stage = registers + THREED_PROGRAM + PROGRAM_STEP * i;
        if (stage[0] & 1 || i == VERTEX_STAGE) {
            programs[i] = program_find(base + stage[1]);
        }
    }
}

static struct durian_shader_environment describe_environment(
    const uint32_t *registers)
{
    struct durian_shader_environment environment = {
        .depth_range = !(registers[THREED_DEPTH_MODE] & 1),
        .texture_slot = registers[THREED_TEXTURE_CONSTANT_SLOT] & 0x1f,
        .points = drawing.points,
        .alpha_test = alpha_relation(registers),
        .early_tests = registers[THREED_EARLY_DEPTH] & 1,
        .clip_distances = registers[THREED_CLIP_DISTANCES] & 0xff,
    };
    memcpy(environment.targets, pass.shape.kinds, sizeof(pass.shape.kinds));
    for (uint32_t i = 0; i < ATTRIBUTE_COUNT; i++) {
        environment.attributes[i] =
            attribute_kind(registers[THREED_ATTRIBUTE + i]);
    }

    return environment;
}

static void choose_module(const uint32_t *registers, bool points)
{
    if (!is_dirty(GROUP_PROGRAM | GROUP_ENVIRONMENT | GROUP_VERTEX)
        && points == drawing.points && drawing.epoch == metal.epoch) {
        return;
    }

    struct module_key key;
    memset(&key, 0, sizeof(key));
    drawing.points = points;
    find_programs(registers, key.programs);
    if (!key.programs[VERTEX_STAGE]) {
        drawing.base = NULL;
        drawing.wanted = NULL;
        return;
    }

    key.environment = describe_environment(registers);
    struct module *base = module_find(&key);
    if (base != drawing.base) {
        drawing.base = base;
        drawing.wanted = base;
        drawing.key = key;
        drawing.pipeline = NULL;
    }
}

static struct pipeline *pipeline_for(
    const uint32_t *registers, struct module *module)
{
    if (drawing.pipeline && module == drawing.module
        && !is_dirty(GROUP_VERTEX | GROUP_BLEND)) {
        return drawing.pipeline;
    }

    return pipeline_find(registers, module, &pass.shape);
}

static bool choose_translated(const struct channel *channel)
{
    const uint32_t *registers = channel->registers[ENGINE_THREED];
    for (uint32_t i = 0; i < TEXTURE_PASSES; i++) {
        struct module *wanted = drawing.wanted;
        struct module *joined = module_joined(wanted);
        if (!joined) {
            module_wait(wanted, channel->constants[0]);
        }
        bool translated = module_translated(wanted);
        if (translated && !wanted->translation.library) {
            return false;
        }

        struct module *chosen = translated ? wanted : joined;
        if (!stages_bind_textures(channel, chosen)) {
            drawing.wanted = module_find(&drawing.key);
            continue;
        }

        struct pipeline *pipeline = pipeline_for(registers, chosen);
        if (translated && joined && !pipeline_created(pipeline)) {
            chosen = joined;
            stages_bind_textures(channel, joined);
            pipeline = pipeline_for(registers, joined);
        }
        if (chosen != drawing.module || pipeline != drawing.pipeline) {
            drawing.module = chosen;
            drawing.pipeline = pipeline;
            threed.dirty |= GROUP_VERTEX | GROUP_PROGRAM;
        }
        return true;
    }

    gpu_report("module %u does not settle", drawing.wanted->id);
    return false;
}

bool shaders_choose(const struct channel *channel, bool points)
{
    const uint32_t *registers = channel->registers[ENGINE_THREED];
    pass_prepare(registers);
    choose_module(registers, points);
    if (!drawing.wanted || !choose_translated(channel)) {
        return false;
    }

    pass_prepare(registers);
    return true;
}
