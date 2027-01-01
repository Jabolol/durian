#include "audio/render/effect/effect.h"
#include "audio/render/effect/unit.h"

enum { MODES = 5 };

struct early_mode {
    float pre_delay;
    float times[REVERB_TAPS];
    float gains[REVERB_TAPS];
};

static const struct early_mode early_modes[MODES] = {
    {12.5f, {0, 3.5f, 2.8f, 3.9f, 2.7f, 13.4f, 7.9f, 8.4f, 9.9f, 12},
        {.7f, .68f, .7f, .68f, .7f, .68f, .7f, .68f, .68f, .68f}},
    {40, {0, 11.8f, 5.5f, 11.2f, 10.4f, 38.1f, 22.2f, 29.6f, 21.2f, 24.8f},
        {.7f, .68f, .7f, .68f, .7f, .68f, .68f, .68f, .68f, .68f}},
    {50, {0, 41.5f, 20.5f, 41.3f, 0, 29.5f, 33.8f, 45.2f, 46.8f, 0},
        {.5f, .7f, .7f, .68f, .5f, .68f, .68f, .7f, .68f, 0}},
    {50, {33.1f, 43.3f, 22.8f, 37.9f, 14.9f, 35.3f, 17.9f, 34.2f, 0, 43.3f},
        {.93f, .92f, .87f, .86f, .94f, .81f, .8f, .77f, .76f, .65f}},
    {0},
};

static const float late_modes[MODES][LINE_SETS][DELAY_LINES] = {
    {{53.953247f, 79.192566f, 116.238770f, 130.615295f}, {7, 9, 13, 17}},
    {{53.953247f, 79.192566f, 116.238770f, 170.615295f}, {7, 9, 13, 17}},
    {{5, 10, 5, 10}, {1, 1, 1, 1}},
    {{47.03f, 71, 103, 170}, {7, 7, 13, 9}},
    {{53.953247f, 79.192566f, 116.238770f, 170.615295f}, {7, 9, 13, 17}},
};

static void update_early(struct network *network,
    const struct reverb_parameter *parameter, float rate)
{
    const struct early_mode *mode =
        &early_modes[parameter->early_mode < MODES ? parameter->early_mode
                                                   : 0];
    float pre_delay = fixed(parameter->pre_delay);
    for (uint32_t i = 0; i < REVERB_TAPS; i++) {
        bool halved =
            parameter->ports.channel_count == 2 && (i == 4 || i == 5);
        network->taps[i] = durian_line_tap(
            &network->early, (mode->times[i] + pre_delay) * rate);
        network->early_gains[i] = mode->gains[i] * fixed(parameter->early_gain)
            * (halved ? 0.5f : 1);
    }
    network->late_tap =
        durian_line_tap(&network->early, (mode->pre_delay + pre_delay) * rate);
}

static void update_decay(struct network *network, uint32_t i,
    const struct reverb_parameter *parameter, float rate)
{
    float samples = (float) (network->lines[LINES_FIRST][i].length
        + network->lines[LINES_FEEDBACK][i].length);
    float decay = -3 * samples / (fixed(parameter->decay_time) * rate);
    float high_ratio = fixed(parameter->high_decay_ratio);
    float high = high_ratio < 0.995f
        ? power_of_ten((1 / high_ratio - 1) * 2 / 100 * (decay / 10))
        : 1;
    float damping = durian_damping(high, 1280 / rate);
    network->filter_state[i] = 0;
    network->filter[0][i] =
        power_of_ten(decay / 1000) * (1 - damping) * (float) M_SQRT1_2;
    network->filter[2][i] = damping;
}

static void update_late(struct network *network,
    const struct reverb_parameter *parameter, float rate)
{
    uint32_t mode = parameter->late_mode < MODES ? parameter->late_mode : 0;
    for (uint32_t i = 0; i < DELAY_LINES; i++) {
        for (uint32_t set = 0; set < LINES_SECOND; set++) {
            durian_line_resize(
                &network->lines[set][i], late_modes[mode][set][i] * rate);
        }
        update_decay(network, i, parameter, rate);
    }
    network->diffusion[LINES_FIRST] =
        0.6f * (1 - fixed(parameter->coloration));
    network->low_pass_gain = fixed(parameter->in_gain);
    network->wet_gain = fixed(parameter->out_gain);
    network->late_gain = fixed(parameter->late_gain);
    network->dry_gain = fixed(parameter->dry_gain);
}

void durian_reverb_render(struct effect *effect, const struct routing *routing)
{
    const struct reverb_parameter *parameter = &effect->input.reverb;
    struct network *network = &effect->state.network;
    float rate = fixed_rate(parameter->sample_rate);
    if (effect->status == STATUS_INITIALIZE) {
        *network = durian_network_create(effect->memory,
            routing->revision >= LONG_DELAY_REVISION ? 350 : 150,
            late_modes[MODES - 1], rate);
    }
    if (effect->status != STATUS_CURRENT) {
        update_early(network, parameter, rate);
        update_late(network, parameter, rate);
    }
    if (effect->input.enabled) {
        durian_network_run(network, routing, REVERB_TAPS);
    }
}
