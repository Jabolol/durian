#pragma once

#include <stdint.h>

#define EFFECT_MEMORY (2u << 20)

struct line {
    float *samples;
    uint32_t capacity;
    uint32_t length;
    uint32_t position;
};

struct line durian_line_create(float **memory, float length);

void durian_line_resize(struct line *line, float length);

uint32_t durian_line_tap(const struct line *line, float distance);

static inline float line_oldest(const struct line *line)
{
    return line->samples[line->position];
}

static inline float line_ago(const struct line *line, uint32_t distance)
{
    uint32_t position = line->position + line->length - distance;
    return line->samples[position >= line->length ? position - line->length
                                                  : position];
}

static inline void line_push(struct line *line, float sample)
{
    line->samples[line->position] = sample;
    line->position++;
    if (line->position == line->length) {
        line->position = 0;
    }
}

static inline float line_swap(struct line *line, float sample)
{
    float oldest = line_oldest(line);
    line_push(line, sample);
    return oldest;
}

static inline float line_diffuse(struct line *line, float sample, float gain)
{
    float inner = sample - line_oldest(line) * gain;
    return line_swap(line, inner) + inner * gain;
}
