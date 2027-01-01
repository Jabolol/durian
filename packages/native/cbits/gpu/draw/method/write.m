#include "gpu/draw/condition/condition.h"
#include "gpu/draw/state.h"

#define SHADOW_TRACK_FILTER 1
#define SHADOW_REPLAY       3

static bool run_control(
    struct channel *channel, uint32_t method, uint32_t value)
{
    struct macro_memory *macros = &channel->macros;
    switch (method) {
        case THREED_MACRO_CODE_POINTER: macros->code_pointer = value; break;
        case THREED_MACRO_CODE: macro_upload(channel, value); break;
        case THREED_MACRO_START_POINTER: macros->start_pointer = value; break;
        case THREED_MACRO_START:
            macros->start[macros->start_pointer++ % MACRO_COUNT] = value;
            break;
        case THREED_SHADOW_MODE: channel->shadow_mode = value & 3; break;
        case THREED_FIRMWARE_CALL_4:
            channel->registers[ENGINE_THREED][THREED_SCRATCH] = 1;
            break;
        case THREED_CONSTANT_DATA ... THREED_CONSTANT_DATA_LAST:
            constants_write(channel, &value, 1);
            break;
        case THREED_CONSTANT_BIND ... THREED_CONSTANT_BIND_LAST:
            constants_bind(
                channel, (method - THREED_CONSTANT_BIND) / 8, value);
            break;
        default: return false;
    }

    return true;
}

static void run(struct channel *channel, uint32_t method, uint32_t value)
{
    const uint32_t *registers = channel->registers[ENGINE_THREED];
    if (run_control(channel, method, value)
        || method_draw(registers, method, value)) {
        return;
    }

    threed_flush();
    switch (method) {
        case THREED_LAUNCH_UPLOAD:
            upload_launch(channel, ENGINE_THREED, value);
            break;
        case THREED_UPLOAD_DATA:
            upload_words(channel, ENGINE_THREED, &value, 1);
            break;
        case THREED_INCREMENT_SYNCPOINT: fifo_increment(value & 0xfff); break;
        case THREED_CLEAR: clear_run(registers, value); break;
        case THREED_REPORT: report_run(registers, value); break;
        case THREED_RESET_COUNTER: report_reset(value); break;
        case THREED_INVALIDATE_SAMPLERS:
        case THREED_INVALIDATE_HEADERS: metal.epoch++; break;
        default: break;
    }
}

void threed_write(struct channel *channel, uint32_t method, uint32_t value)
{
    if (method >= MACRO_BASE) {
        return;
    }
    if (channel->shadow_mode <= SHADOW_TRACK_FILTER) {
        channel->shadow[method] = value;
    } else if (channel->shadow_mode == SHADOW_REPLAY
        && (method < THREED_MACRO_CODE_POINTER
            || method > THREED_SHADOW_MODE)) {
        value = channel->shadow[method];
    }

    uint32_t *slot = &channel->registers[ENGINE_THREED][method];
    uint16_t group = register_groups[method];
    if (group == GROUP_ACTION) {
        *slot = value;
        run(channel, method, value);
    } else if (group && *slot != value) {
        threed_flush();
        *slot = value;
        threed.dirty |= group;
    } else {
        *slot = value;
    }
}

void threed_write_many(struct channel *channel, uint32_t method,
    const uint32_t *values, uint32_t count)
{
    if (method >= THREED_CONSTANT_DATA
        && method <= THREED_CONSTANT_DATA_LAST) {
        constants_write(channel, values, count);
        return;
    }
    if (method == THREED_UPLOAD_DATA) {
        threed_flush();
        upload_words(channel, ENGINE_THREED, values, count);
        return;
    }

    for (uint32_t i = 0; i < count; i++) {
        threed_write(channel, method, values[i]);
    }
}
