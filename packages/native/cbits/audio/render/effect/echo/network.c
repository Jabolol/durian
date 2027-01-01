#include "audio/render/effect/echo/network.h"

#include <math.h>

static const uint8_t field_routes[CHANNELS + 1][FIELD_TAPS] = {
    [2] = {0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0, 1, 1, 1},
    [4] = {0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 0, 0, 0, 0, 3, 3, 3},
    [6] = {2, 0, 0, 1, 1, 1, 1, 4, 4, 4, 1, 1, 1, 0, 0, 0, 0, 5, 5, 5},
};

static const uint8_t reverb_routes[CHANNELS + 1][REVERB_TAPS] = {
    [2] = {0, 0, 1, 1, 0, 1, 0, 0, 1, 1},
    [4] = {0, 0, 1, 1, 0, 1, 2, 2, 3, 3},
    [6] = {0, 0, 1, 1, 2, 2, 4, 4, 5, 5},
};

struct network durian_network_create(float *memory, float longest,
    const float times[LINE_SETS][DELAY_LINES], float rate)
{
    struct network network = {.early_gain = 1, .wet_gain = 1};
    network.early = durian_line_create(&memory, longest * rate + 1);
    network.center = durian_line_create(&memory, 5 * rate);
    for (uint32_t set = 0; set < LINE_SETS; set++) {
        for (uint32_t i = 0; i < DELAY_LINES; i++) {
            network.lines[set][i] =
                durian_line_create(&memory, times[set][i] * rate);
        }
    }
    return network;
}

float durian_damping(float gain, float degrees)
{
    float a = 1 - gain;
    float b = 2 - 2 * gain * cosf(degrees * (float) M_PI / 180);
    return a > 0 ? (b - sqrtf(b * b - 4 * a * a)) / (2 * a) : 0;
}

static inline __attribute__((always_inline)) void reflect(
    const struct network *network, uint32_t taps, const uint8_t *routes,
    uint32_t channels, float wet[CHANNELS])
{
    float low_frequency = 0;
    for (uint32_t i = 0; i < taps; i++) {
        float tap = line_ago(&network->early, network->taps[i])
            * network->early_gains[i] * network->early_gain;
        wet[routes[i]] += tap;
        low_frequency += tap;
    }
    if (channels == CHANNELS) {
        wet[3] += low_frequency * 0.2f;
    }
}

static inline __attribute__((always_inline)) void circulate(
    struct network *network, uint32_t sets, float late,
    float mixed[DELAY_LINES])
{
    float feedback[DELAY_LINES];
    for (uint32_t i = 0; i < DELAY_LINES; i++) {
        float oldest = line_oldest(&network->lines[LINES_FEEDBACK][i]);
        feedback[i] =
            oldest * network->filter[0][i] + network->filter_state[i];
        network->filter_state[i] = feedback[i] * network->filter[2][i];
        if (sets == LINE_SETS) {
            network->filter_state[i] = oldest * network->filter[1][i]
                + feedback[i] * network->filter[2][i];
        }
    }
    mixed[0] = late + feedback[2] + feedback[1];
    mixed[1] = late - feedback[0] - feedback[3];
    mixed[2] = late + feedback[0] - feedback[3];
    mixed[3] = late + feedback[1] - feedback[2];
    for (uint32_t i = 0; i < DELAY_LINES; i++) {
        for (uint32_t set = LINES_FIRST; set < sets; set++) {
            mixed[i] = line_diffuse(
                &network->lines[set][i], mixed[i], network->diffusion[set]);
        }
        line_push(&network->lines[LINES_FEEDBACK][i], mixed[i]);
    }
}

static inline __attribute__((always_inline)) void spread(
    const float late[DELAY_LINES], uint32_t channels, struct line *center,
    float wet[CHANNELS])
{
    if (channels == 1) {
        wet[0] += late[0] + late[1] + late[2] + late[3];
    } else if (channels == 2) {
        wet[0] += late[0] + late[2];
        wet[1] += late[1] + late[3];
    } else if (channels == 4) {
        for (uint32_t i = 0; i < DELAY_LINES; i++) {
            wet[i] += late[i];
        }
    } else {
        wet[0] += late[0];
        wet[1] += late[1];
        wet[2] += line_swap(center, 0.5f * (late[2] - late[3]));
        wet[3] += late[3];
        wet[4] += late[2];
        wet[5] += late[3];
    }
}

static inline __attribute__((always_inline)) void run(struct network *network,
    const struct routing *routing, uint32_t taps, const uint8_t *routes,
    uint32_t sets)
{
    uint32_t channels = routing->channels;
    for (uint32_t s = 0; s < routing->count; s++) {
        float wet[CHANNELS] = {0};
        float mixed[DELAY_LINES];
        float late =
            line_ago(&network->early, network->late_tap) * network->late_gain;
        reflect(network, taps, routes, channels, wet);
        float sum = 0;
        for (uint32_t i = 0; i < channels; i++) {
            sum += routing->in[i][s];
        }
        network->low_pass = sum * network->low_pass_gain
            + network->low_pass * network->low_pass_feedback;
        line_push(&network->early, network->low_pass);
        circulate(network, sets, late, mixed);
        spread(mixed, channels, &network->center, wet);
        for (uint32_t i = 0; i < channels; i++) {
            routing->out[i][s] = routing->in[i][s] * network->dry_gain
                + wet[i] * network->wet_gain;
        }
    }
}

void durian_network_run(
    struct network *network, const struct routing *routing, uint32_t taps)
{
    uint32_t channels = routing->channels;
    if (taps == FIELD_TAPS) {
        run(network, routing, FIELD_TAPS, field_routes[channels], LINE_SETS);
    } else {
        run(network, routing, REVERB_TAPS, reverb_routes[channels],
            LINES_SECOND);
    }
}
