#pragma once

#import "gpu/shader/translate.h"

#define SCRIPT_HELPERS 8
#define SCRIPT_SLOT    13

void scripts_create(void);
struct durian_shader_function *script_keep(
    const struct durian_shader_function *function);
bool script_suits(const struct durian_shader_function *function, uint8_t kind);
MTL4FunctionDescriptor *script_stage(
    const struct durian_shader_function *function, uint8_t kind);
