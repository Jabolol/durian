#include "audio/render/effect/line.h"

#include <math.h>
#include <string.h>

static uint32_t whole_samples(float length, uint32_t limit)
{
    if (!(length >= 1)) {
        return 1;
    }
    return length < (float) limit ? (uint32_t) lrintf(length) : limit;
}

struct line durian_line_create(float **memory, float length)
{
    uint32_t samples = whole_samples(length, EFFECT_MEMORY);
    struct line line = {*memory, samples, samples, 0};
    memset(line.samples, 0, samples * sizeof(float));
    *memory += samples;
    return line;
}

void durian_line_resize(struct line *line, float length)
{
    uint32_t samples = whole_samples(length, line->capacity);
    if (samples != line->length) {
        line->length = samples;
        line->position = 0;
    }
}

uint32_t durian_line_tap(const struct line *line, float distance)
{
    return whole_samples(distance + 1, line->length);
}
