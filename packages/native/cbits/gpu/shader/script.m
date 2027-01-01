#import "gpu/shader/script.h"

#include <assert.h>
#include <stdlib.h>
#include <string.h>

#import "gpu/metal/metal.h"
#import "gpu/shader/half.h"

#define PIXEL_FORMS 6

extern const char durian_scripts[];
extern const char durian_scripts_end[];

static struct {
    __strong id<MTLLibrary> library;
    __strong dispatch_group_t loaded;
} scripts;

struct durian_shader_function *script_keep(
    const struct durian_shader_function *function)
{
    struct durian_shader_function *kept = malloc(sizeof(*kept));
    uint8_t *script = malloc(function->script_size);
    assert(kept && script && "failed to keep a script");
    memcpy(script, function->script, function->script_size);
    *kept = *function;
    kept->script = script;
    for (uint8_t i = 0; i < DURIAN_SHADER_HELPERS; i++) {
        if (kept->helpers[i] != DURIAN_SHADER_UNUSED) {
            kept->helpers[i] = SCRIPT_HELPERS + i;
        }
    }

    return kept;
}

static MTL4FunctionDescriptor *pixel_stage(
    bool depth, bool discards, uint32_t kind)
{
    MTLFunctionConstantValues *values = [MTLFunctionConstantValues new];
    [values setConstantValue:&depth type:MTLDataTypeBool atIndex:0];
    [values setConstantValue:&discards type:MTLDataTypeBool atIndex:1];
    [values setConstantValue:&kind type:MTLDataTypeUInt atIndex:2];
    MTL4SpecializedFunctionDescriptor *stage =
        [MTL4SpecializedFunctionDescriptor new];
    stage.functionDescriptor =
        metal_function(scripts.library, @"script_fragment");
    stage.constantValues = values;
    return stage;
}

static MTL4FunctionDescriptor *vertex_stage(void)
{
    return metal_function(scripts.library, @"script_vertex");
}

bool script_suits(const struct durian_shader_function *function, uint8_t kind)
{
    return !kind || (!function->depth && !function->discards);
}

MTL4FunctionDescriptor *script_stage(
    const struct durian_shader_function *function, uint8_t kind)
{
    dispatch_group_wait(scripts.loaded, DISPATCH_TIME_FOREVER);
    return function->role == ROLE_VERTEX
        ? vertex_stage()
        : pixel_stage(function->depth, function->discards, kind);
}

static void warm(void)
{
    static const struct {
        bool depth;
        bool discards;
        uint32_t kind;
    } pixels[PIXEL_FORMS] = {{0}, {.depth = true}, {.discards = true},
        {true, true, 0}, {.kind = 1}, {.kind = 2}};
    dispatch_apply(PIXEL_FORMS + 1, DISPATCH_APPLY_AUTO, ^(size_t i) {
        bool pixel = i < PIXEL_FORMS;
        metal_pipeline(half_descriptor(pixel ? nil : vertex_stage(),
                           pixel ? pixel_stage(pixels[i].depth,
                                       pixels[i].discards, pixels[i].kind)
                                 : nil),
            nil);
    });
}

void scripts_create(void)
{
    scripts.loaded = dispatch_group_create();
    dispatch_group_async(scripts.loaded,
        dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
            scripts.library =
                metal_library(durian_scripts, durian_scripts_end);
            warm();
        });
}
