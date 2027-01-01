#include <assert.h>
#include <stdlib.h>
#include <string.h>

#include "gpu/hash.h"
#include "gpu/metal/backend.h"
#import "gpu/shader/half.h"
#import "gpu/shader/script.h"

#define MODULE_LIMIT 0x4000
#define MODULE_TABLE 0x8000
#define JUMP_TABLES  1
#define STAGE_VERTEX 1
#define STAGE_PIXEL  5

static struct {
    void *table[MODULE_TABLE];
    uint32_t count;
} modules;

static struct module *create(const struct module_key *key)
{
    assert(modules.count < MODULE_LIMIT && "too many shader modules");
    struct module *module = calloc(1, sizeof(*module));
    assert(module && "failed to keep a shader module");
    module->key = *key;
    module->id = ++modules.count;
    return module;
}

static struct durian_shader_request request_of(const struct module_key *key)
{
    struct durian_shader_request request = {
        .textures = key->textures,
        .texture_count = key->texture_count,
        .environment = key->environment,
    };
    for (uint32_t i = 0; i < DURIAN_SHADER_STAGES; i++) {
        if (key->programs[i]) {
            const struct program *program = program_at(key->programs[i]);
            request.stages[i] = program->code;
            request.sizes[i] = program->size;
        }
    }

    return request;
}

static bool can_join(const struct module_key *key)
{
    struct durian_shader_environment environment = key->environment;
    memset(environment.attributes, 0, sizeof(environment.attributes));
    environment.targets[0] = 0;
    environment.points = 0;
    return key->programs[STAGE_VERTEX] && key->programs[STAGE_PIXEL]
        && !key->programs[0] && !key->programs[2] && !key->programs[3]
        && !key->programs[4] && !key->texture_count
        && !memcmp(&environment, &half_environment, sizeof(environment));
}

static bool is_usable(
    const struct half *half, enum role role, const struct module_key *key)
{
    return atomic_load(&half->ready)
        && (role == ROLE_VERTEX ? !key->environment.points
                                : half->translation.functions[role]->kind
                    == key->environment.targets[0]);
}

static bool is_improvable(const struct module *module)
{
    const struct module *joined = module->joined;
    return (!joined->vertex
               && is_usable(
                   joined->halves[ROLE_VERTEX], ROLE_VERTEX, &module->key))
        || (!joined->pixel
            && is_usable(
                joined->halves[ROLE_FRAGMENT], ROLE_FRAGMENT, &module->key));
}

static id<MTLLibrary> take_stage(
    struct module *joined, enum role role, uint32_t program)
{
    const struct half *half = half_take(program_at(program));
    bool usable = is_usable(half, role, &joined->key);
    joined->halves[role] = half;
    joined->translation.functions[role] =
        usable ? half->translation.functions[role] : half->translation.script;
    return usable ? half->translation.library : nil;
}

static bool can_play(const struct module *joined)
{
    const struct durian_shader_function *const *functions =
        joined->translation.functions;
    return functions[ROLE_VERTEX] && functions[ROLE_FRAGMENT]
        && (joined->pixel
            || script_suits(
                functions[ROLE_FRAGMENT], joined->key.environment.targets[0]));
}

struct module *module_joined(struct module *module)
{
    const struct module_key *key = &module->key;
    if (module->joined ? !is_improvable(module) : !can_join(key)) {
        return module->joined;
    }

    struct module *joined = create(key);
    joined->paired = true;
    joined->vertex =
        take_stage(joined, ROLE_VERTEX, key->programs[STAGE_VERTEX]);
    joined->pixel =
        take_stage(joined, ROLE_FRAGMENT, key->programs[STAGE_PIXEL]);
    if (!can_play(joined)) {
        joined->vertex = nil;
        joined->pixel = nil;
        free(joined);
        return NULL;
    }

    module->joined = joined;
    return joined;
}

struct module *module_find(const struct module_key *key)
{
    uint64_t hash = hash_bytes(key, sizeof(*key), 0);
    void **slot =
        hash_slot(modules.table, MODULE_TABLE, hash, key, sizeof(*key));
    if (*slot) {
        return *slot;
    }

    struct module *module = create(key);
    module->hash = hash;
    module->translation.request = request_of(&module->key);
    *slot = module;
    translate_later(&module->translation, module_joined(module));
    return module;
}

static void report_failure(const struct module *module)
{
    for (uint32_t i = 0; i < DURIAN_SHADER_STAGES; i++) {
        uint32_t id = module->key.programs[i];
        if (id) {
            const struct program *program = program_at(id);
            gpu_report("module %u stage %u: %u bytes, hash %016llx",
                module->id, i, program->size, program->hash);
        }
    }
}

bool module_translated(const struct module *module)
{
    return atomic_load_explicit(
               &module->translation.done, memory_order_acquire)
        && !module->translation.wants_tables;
}

void module_wait(struct module *module, const struct constant_binding *tables)
{
    struct translation *translation = &module->translation;
    if (module_translated(module)) {
        return;
    }

    translate_wait(translation);
    if (translation->wants_tables && tables[JUMP_TABLES].address) {
        struct constant_binding table = tables[JUMP_TABLES];
        struct span span = address_span(table.address, table.size);
        backend_settle(span.offset, span.size);
        translation->request.jump_tables = span.bytes;
        translation->request.jump_table_size = (uint32_t) span.size;
        atomic_store(&translation->done, false);
        translate_later(translation, false);
        translate_wait(translation);
    }
    translation->wants_tables = false;
    if (!translation->library) {
        report_failure(module);
    }
}
