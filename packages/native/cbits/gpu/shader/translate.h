#pragma once

#import <Metal/Metal.h>
#include <stdatomic.h>

#include "durian/gpu/shader.h"

enum role {
    ROLE_VERTEX,
    ROLE_FRAGMENT,
    ROLE_COUNT,
};

struct translation {
    struct translation *next;
    uint32_t turn;
    struct durian_shader_request request;
    const struct durian_shader_function *functions[ROLE_COUNT];
    const struct durian_shader_function *script;
    bool wants_tables;
    bool ahead;
    _Atomic bool done;
    void (*finished)(struct translation *translation);
    __strong id<MTLLibrary> library;
};

void translate_place(struct translation **at, struct translation *translation);
void translate_later(struct translation *translation, bool ahead);
void translate_wait(struct translation *translation);

void halves_create(void);
