#include "gpu/command/maxwell.h"
#include "gpu/draw/state.h"

static void write_one(struct channel *channel, enum engine engine,
    uint32_t method, uint32_t value)
{
    switch (engine) {
        case ENGINE_THREED: threed_write(channel, method, value); return;
        case ENGINE_TWOD: twod_write(channel, method, value); return;
        case ENGINE_COPY: copy_write(channel, method, value); return;
        default: break;
    }

    channel->registers[engine][method] = value;
    if (engine == ENGINE_INLINE && method == UPLOAD_LAUNCH) {
        upload_launch(channel, engine, value);
    }
}

void engine_write(struct channel *channel, enum engine engine, uint32_t method,
    const uint32_t *values, uint32_t count, uint32_t step)
{
    if (engine == ENGINE_THREED && !step) {
        threed_write_many(channel, method, values, count);
        return;
    }
    if (engine != ENGINE_THREED) {
        threed_flush();
    }
    if (method == UPLOAD_DATA
        && (engine == ENGINE_THREED || engine == ENGINE_INLINE)) {
        upload_words(channel, engine, values, count);
        return;
    }

    for (uint32_t i = 0; i < count; i++) {
        write_one(channel, engine, method + i * step, values[i]);
    }
}
