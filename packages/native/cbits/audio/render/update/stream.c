#include "audio/render/update/update.h"

struct PACKED fixed_input {
    uint8_t enabled;
    uint8_t reserved;
    int16_t coefficients[COEFFICIENTS];
};

static uint8_t *take(struct stream *stream, size_t size)
{
    if (stream->failed || size > stream->size - stream->offset) {
        stream->failed = true;
        return NULL;
    }
    uint8_t *data = stream->data + stream->offset;
    stream->offset += size;
    return data;
}

void durian_update_read(struct update *update, void *out, size_t size)
{
    const uint8_t *data = take(&update->in, size);
    if (data) {
        memcpy(out, data, size);
    } else {
        memset(out, 0, size);
    }
}

void durian_update_skip(struct update *update, size_t size)
{
    take(&update->in, size);
}

void durian_update_write(struct update *update, const void *in, size_t size)
{
    uint8_t *data = take(&update->out, size);
    if (data) {
        memcpy(data, in, size);
    }
}

void durian_update_biquads(
    struct update *update, struct biquad biquads[BIQUADS])
{
    if (update->renderer->revision >= FLOAT_BIQUAD_REVISION) {
        durian_update_read(update, biquads, BIQUADS * sizeof(struct biquad));
        return;
    }
    for (uint32_t i = 0; i < BIQUADS; i++) {
        struct fixed_input input;
        durian_update_read(update, &input, sizeof(input));
        biquads[i] = durian_biquad_fixed(input.enabled, input.coefficients);
    }
}

static uint32_t close_section(struct stream *stream)
{
    size_t size = stream->offset - stream->section;
    stream->section = stream->offset;
    return (uint32_t) size;
}

bool durian_section_end(struct update *update, enum section section)
{
    update->response.sizes[section] = close_section(&update->out);
    return close_section(&update->in) == update->header.sizes[section];
}
