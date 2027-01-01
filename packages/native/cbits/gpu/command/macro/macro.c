#include "gpu/command/macro/macro.h"

#include <assert.h>
#include <string.h>

void macro_upload(struct channel *channel, uint32_t word)
{
    struct macro_memory *macros = &channel->macros;
    uint32_t kind = bits(word, 0, 3);
    uint32_t shift = bits(word, 17, 5);
    macros->code[macros->code_pointer++ % MACRO_WORDS] =
        (struct macro_operation) {
            .kind = (uint8_t) (kind == KIND_ALU ? KIND_ALU_ADD + shift : kind),
            .assign = (uint8_t) bits(word, 4, 3),
            .exit = (uint8_t) bits(word, 7, 1),
            .target = (uint8_t) bits(word, 8, 3),
            .first = (uint8_t) bits(word, 11, 3),
            .second = (uint8_t) bits(word, 14, 3),
            .shift = (uint8_t) shift,
            .position = (uint8_t) bits(word, 27, 5),
            .mask = bits(UINT32_MAX, 0, bits(word, 22, 5)),
            .immediate = (int32_t) word >> 14,
        };
}

void macro_flush(struct channel *channel)
{
    struct macro_memory *macros = &channel->macros;
    if (macros->pending) {
        macro_run(channel, macros->pending - 1);
        macros->pending = 0;
        macros->count = 0;
    }
}

void macro_call(struct channel *channel, uint32_t method,
    const uint32_t *values, uint32_t count)
{
    struct macro_memory *macros = &channel->macros;
    uint32_t index = (method - MACRO_BASE) / 2 % MACRO_COUNT;
    if (!(method & 1) || macros->pending != index + 1) {
        macro_flush(channel);
        macros->pending = index + 1;
    }

    assert(macros->count + count <= PARAMETER_COUNT
        && "too many macro parameters");
    memcpy(macros->parameters + macros->count, values, count * 4ull);
    macros->count += count;
}
