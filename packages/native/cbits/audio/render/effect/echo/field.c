#include "audio/render/effect/effect.h"
#include "audio/render/effect/unit.h"

static const float feedback_minimum[DELAY_LINES] = {5, 6, 13, 14};
static const float longest_times[LINE_SETS][DELAY_LINES] = {
    {45.7042f, 82.7817f, 149.938f, 271.576f},
    {17, 13, 9, 7},
    {19, 11, 10, 6},
};
static const float early_times[FIELD_TAPS] = {0.017136f, 0.059154f, 0.161733f,
    0.390186f, 0.425262f, 0.455411f, 0.689737f, 0.745910f, 0.833844f,
    0.859502f, 0, 0.075024f, 0.168788f, 0.299901f, 0.337443f, 0.371903f,
    0.599011f, 0.716741f, 0.817859f, 0.851664f};

static const float early_gains[FIELD_TAPS] = {0.67096f, 0.61027f, 1, 0.35680f,
    0.68361f, 0.65978f, 0.51939f, 0.24712f, 0.45945f, 0.45021f, 0.64196f,
    0.54879f, 0.92925f, 0.38270f, 0.72867f, 0.69794f, 0.54640f, 0.24563f,
    0.45214f, 0.44042f};

static void update_early(struct network *network,
    const struct field_parameter *parameter, float rate)
{
    float gain = power_of_ten(parameter->room_high_gain / 2000);
    float angle =
        256 * parameter->high_reference / (float) parameter->sample_rate;
    float span = parameter->reverb_delay * 0.9998f + 0.02f;
    float reflections = parameter->room_gain + parameter->reflections_gain;
    network->early_gain = power_of_ten(reflections / 2000);
    for (uint32_t i = 0; i < FIELD_TAPS; i++) {
        float time = parameter->reflections_delay + early_times[i] * span;
        network->taps[i] =
            durian_line_tap(&network->early, time * 1000 * rate);
        network->early_gains[i] = early_gains[i];
    }
    network->low_pass_feedback = fminf(durian_damping(gain, angle), 0.99723f);
    network->low_pass_gain = 1 - network->low_pass_feedback;
    network->low_pass = 0;
}

static void update_decay(struct network *network, uint32_t i,
    const struct field_parameter *parameter)
{
    float rate = (float) parameter->sample_rate;
    float samples = (float) (network->lines[LINES_FEEDBACK][i].length
        + network->lines[LINES_FIRST][i].length
        + network->lines[LINES_SECOND][i].length);
    float low = -60 * samples / (parameter->decay_time * rate);
    float high = low / parameter->high_decay_ratio;
    float angle = 64 * parameter->high_reference / rate * (float) M_PI / 180;
    float cotangent = cosf(angle) / sinf(angle);
    float tilt = power_of_ten((high - low) / 40);
    float level = power_of_ten((high + low) / 40) * (float) M_SQRT1_2;
    float scale = 1 / (cotangent + tilt);
    network->filter[0][i] = level * (tilt * cotangent + 1) * scale;
    network->filter[1][i] = level * (1 - tilt * cotangent) * scale;
    network->filter[2][i] = (cotangent - tilt) * scale;
    network->filter_state[i] = 0;
}

static void update_late(struct network *network,
    const struct field_parameter *parameter, float rate)
{
    float density = parameter->density / 100;
    float delay = parameter->reflections_delay + parameter->reverb_delay;
    float reverberation = parameter->room_gain + parameter->reverb_gain;
    network->late_tap = durian_line_tap(&network->early, delay * 1000 * rate);
    network->late_gain = power_of_ten(reverberation / 2000);
    network->dry_gain = parameter->dry_gain;
    for (uint32_t i = 0; i < DELAY_LINES; i++) {
        float range = longest_times[LINES_FEEDBACK][i] - feedback_minimum[i];
        durian_line_resize(&network->lines[LINES_FEEDBACK][i],
            (feedback_minimum[i] + density * range) * rate);
        update_decay(network, i, parameter);
    }
    network->diffusion[LINES_FIRST] = 0.006f * parameter->diffusion;
    network->diffusion[LINES_SECOND] = -0.9f * network->diffusion[LINES_FIRST];
}

void durian_field_render(struct effect *effect, const struct routing *routing)
{
    const struct field_parameter *parameter = &effect->input.field;
    struct network *network = &effect->state.network;
    float rate = usable_rate((float) parameter->sample_rate / 1000);
    if (effect->status == STATUS_INITIALIZE) {
        *network =
            durian_network_create(effect->memory, 400, longest_times, rate);
    }
    if (effect->status != STATUS_CURRENT) {
        update_early(network, parameter, rate);
        update_late(network, parameter, rate);
    }
    if (effect->input.enabled) {
        durian_network_run(network, routing, FIELD_TAPS);
    }
}
