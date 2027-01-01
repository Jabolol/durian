#pragma once

#include "audio/render/effect/line.h"
#include "audio/render/format.h"

enum {
    DELAY_LINES = 4,
    REVERB_TAPS = 10,
    FIELD_TAPS = 20,
};

enum line_set {
    LINES_FEEDBACK,
    LINES_FIRST,
    LINES_SECOND,
    LINE_SETS,
};

struct routing {
    const float *in[MIX_VOLUMES];
    float *out[MIX_VOLUMES];
    uint32_t channels;
    uint32_t count;
    uint32_t revision;
};

struct network {
    struct line early;
    struct line center;
    struct line lines[LINE_SETS][DELAY_LINES];
    uint32_t taps[FIELD_TAPS];
    float early_gains[FIELD_TAPS];
    uint32_t late_tap;
    float early_gain;
    float late_gain;
    float dry_gain;
    float wet_gain;
    float low_pass_gain;
    float low_pass_feedback;
    float low_pass;
    float diffusion[LINE_SETS];
    float filter[3][DELAY_LINES];
    float filter_state[DELAY_LINES];
};

struct network durian_network_create(float *memory, float longest,
    const float times[LINE_SETS][DELAY_LINES], float rate);

float durian_damping(float gain, float degrees);

void durian_network_run(
    struct network *network, const struct routing *routing, uint32_t taps);
