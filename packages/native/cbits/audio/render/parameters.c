#include "audio/render/parameters.h"

#include "audio/render/performance.h"
#include "durian/audio/sound.h"

enum { LIMIT_COUNT = 1024 };

static uint64_t align(uint64_t size, uint64_t alignment)
{
    return (size + alignment - 1) & ~(alignment - 1);
}

bool durian_renderer_supported(const void *data)
{
    const struct parameters *parameters = data;
    uint32_t rate = parameters->sample_rate;
    uint32_t revision = parameters->revision - REVISION_MAGIC;
    const uint32_t counts[] = {parameters->mix_buffer_count,
        parameters->sub_mix_count, parameters->voice_count,
        parameters->sink_count, parameters->effect_count,
        parameters->performance_frame_count, parameters->splitter_count,
        parameters->destination_count};
    bool fits = parameters->mix_buffer_count && parameters->voice_count;
    for (uint32_t i = 0; i < sizeof(counts) / sizeof(counts[0]); i++) {
        fits = fits && counts[i] <= LIMIT_COUNT;
    }
    return fits && (rate == 48000 || rate == 32000)
        && parameters->sample_count == rate / 200 && revision
        && !(revision & 0xFFFFFF) && revision >> 24 <= LAST_REVISION;
}

uint64_t durian_renderer_work_buffer_size(const void *data)
{
    const struct parameters *parameters = data;
    uint32_t revision = revision_of(parameters);
    uint64_t buffers = parameters->mix_buffer_count + (uint64_t) CHANNELS;
    uint64_t mixes = parameters->sub_mix_count + 1ull;
    uint64_t voices = parameters->voice_count;
    uint64_t effects = parameters->effect_count;
    uint64_t destinations = parameters->destination_count;
    uint64_t frames = parameters->performance_frame_count;
    bool splits = revision >= SPLITTER_REVISION;
    bool filters = revision >= SPLITTER_BIQUAD_REVISION;
    uint64_t frame =
        durian_performance_frame_size(revision, entries_of(parameters));
    const uint64_t sizes[] = {
        align(4 * buffers * parameters->sample_count, 64),
        4 * FRAME * buffers
            * (parameters->sink_count + parameters->sub_mix_count),
        4 * align(parameters->mix_buffer_count, 64),
        (0x220 + 0xD0 + 0x100 + 0x100) * voices,
        4 * voices,
        0x940 * mixes,
        4 * effects * mixes,
        4 * mixes,
        splits
            * (4 * mixes * mixes + 12 * mixes + 3 * align(mixes * mixes, 64)),
        0x20 * (effects + voices * WAVE_BUFFERS),
        splits * 0x20ull * parameters->splitter_count,
        splits * (filters ? 0x128 + 0x80 : 0xE0) * destinations,
        revision >= SPLITTER_FIX_REVISION ? 4 * destinations : 0,
        frames ? align(frame * (frames + 1) + 0xC, 0x100) : 0,
    };
    uint64_t total = 0;
    for (uint32_t i = 0; i < sizeof(sizes) / sizeof(sizes[0]); i++) {
        total += align(sizes[i], 16);
    }
    return align(total, 0x1000);
}
