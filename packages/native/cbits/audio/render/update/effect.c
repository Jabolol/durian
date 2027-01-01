#include "audio/render/update/update.h"

enum effect_state {
    EFFECT_ENABLED = 3,
    EFFECT_DISABLED = 4,
};

struct PACKED effect_output {
    uint8_t state;
    uint8_t reserved[15];
    uint8_t result[EFFECT_RESULT_SIZE];
};

static bool has_buffer(uint8_t type)
{
    return type == EFFECT_DELAY || type == EFFECT_REVERB
        || type == EFFECT_FIELD || type == EFFECT_LIMITER;
}

static uint8_t status_of(const struct effect_input *input, uint32_t revision)
{
    static const uint8_t offsets[] = {
        [EFFECT_DELAY] = offsetof(struct delay_parameter, status),
        [EFFECT_REVERB] = offsetof(struct reverb_parameter, status),
        [EFFECT_FIELD] = offsetof(struct field_parameter, status),
        [EFFECT_BIQUAD] = offsetof(struct biquad_float_parameter, status),
        [EFFECT_LIMITER] = offsetof(struct limiter_parameter, status),
        [EFFECT_COMPRESSOR] = offsetof(struct compressor_parameter, status),
    };
    if (input->type == EFFECT_BIQUAD && revision < FLOAT_BIQUAD_REVISION) {
        return input->biquad_fixed.status;
    }
    uint8_t offset = offsets[input->type];
    return offset ? input->bytes[offset] : STATUS_CURRENT;
}

static bool attach_effect(
    struct update *update, const struct effect_input *input)
{
    const struct ring_parameter *ring = &input->ring;
    uint64_t size = durian_ring_size(ring);
    if (has_buffer(input->type)) {
        return durian_update_attach(
            update, input->buffer_address, input->buffer_size);
    }
    if (input->type != EFFECT_AUX && input->type != EFFECT_CAPTURE) {
        return true;
    }
    return durian_update_attach(update, ring->send_info, size)
        && (input->type == EFFECT_CAPTURE
            || durian_update_attach(update, ring->return_info, size));
}

static void update_effect(struct update *update, struct effect *effect)
{
    struct effect_input *input = &effect->input;
    uint8_t type = input->type;
    durian_update_read(update, input, sizeof(*input));
    if (input->type > EFFECT_COMPRESSOR) {
        input->type = EFFECT_NONE;
    }
    if (input->is_new || input->type != type || !effect->mapped) {
        effect->is_new = true;
        effect->mapped = attach_effect(update, input);
        memset(&effect->result, 0, sizeof(effect->result));
    }
    if (effect->is_new) {
        effect->status = STATUS_INITIALIZE;
    } else if (!has_buffer(input->type) || effect->status == STATUS_CURRENT) {
        effect->status = status_of(input, update->renderer->revision);
    }
}

static void sort_effects(struct durian_renderer *renderer)
{
    uint32_t *order = renderer->effect_order;
    const struct effect *effects = renderer->effects;
    for (uint32_t i = 0; i < renderer->effect_count; i++) {
        uint32_t slot = i;
        while (slot
            && effects[order[slot - 1]].input.order > effects[i].input.order) {
            order[slot] = order[slot - 1];
            slot--;
        }
        order[slot] = i;
    }
}

bool durian_update_effects(struct update *update)
{
    struct durian_renderer *renderer = update->renderer;
    size_t size = renderer->revision >= EFFECT_RESULT_REVISION
        ? sizeof(struct effect_output)
        : offsetof(struct effect_output, result);
    for (uint32_t i = 0; i < renderer->effect_count; i++) {
        struct effect *effect = &renderer->effects[i];
        update_effect(update, effect);
        bool enabled =
            effect->is_new || (renderer->active && effect->input.enabled);
        struct effect_output output = {
            .state = enabled ? EFFECT_ENABLED : EFFECT_DISABLED};
        memcpy(output.result, &effect->result, sizeof(output.result));
        durian_update_write(update, &output, size);
    }
    sort_effects(renderer);
    return durian_section_end(update, SECTION_EFFECTS);
}
