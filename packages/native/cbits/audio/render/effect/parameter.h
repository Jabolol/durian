#pragma once

#include "audio/render/format.h"
#include "audio/signal/signal.h"

enum {
    EFFECT_PARAMETER_SIZE = 0xA0,
    EFFECT_RESULT_SIZE = 0x80,
};

struct PACKED channel_ports {
    uint8_t ports[2 * CHANNELS];
    uint16_t channel_max;
    uint16_t channel_count;
};

struct PACKED buffer_mix_parameter {
    uint8_t ports[2 * MIX_VOLUMES];
    float volumes[MIX_VOLUMES];
    uint32_t count;
};

struct PACKED ring_parameter {
    uint8_t ports[2 * MIX_VOLUMES];
    uint32_t channel_count;
    uint32_t reserved0;
    uint32_t storage_samples;
    uint32_t reserved1;
    uint64_t send_info;
    uint64_t reserved2;
    uint64_t return_info;
};

struct PACKED biquad_fixed_parameter {
    uint8_t ports[2 * CHANNELS];
    int16_t coefficients[COEFFICIENTS];
    uint8_t channel_count;
    uint8_t status;
};

struct PACKED biquad_float_parameter {
    uint8_t ports[2 * CHANNELS];
    uint32_t reserved;
    float coefficients[COEFFICIENTS];
    uint8_t channel_count;
    uint8_t status;
};

struct PACKED delay_parameter {
    struct channel_ports ports;
    uint32_t delay_max;
    uint32_t delay;
    int32_t sample_rate;
    int32_t in_gain;
    int32_t feedback_gain;
    int32_t out_gain;
    int32_t dry_gain;
    int32_t spread;
    int32_t low_pass;
    uint8_t status;
};

struct PACKED reverb_parameter {
    struct channel_ports ports;
    int32_t sample_rate;
    uint32_t early_mode;
    int32_t early_gain;
    int32_t pre_delay;
    uint32_t late_mode;
    int32_t late_gain;
    int32_t decay_time;
    int32_t high_decay_ratio;
    int32_t coloration;
    int32_t in_gain;
    int32_t out_gain;
    int32_t dry_gain;
    uint8_t status;
};

struct PACKED field_parameter {
    struct channel_ports ports;
    uint32_t reserved;
    uint32_t sample_rate;
    float room_high_gain;
    float high_reference;
    float decay_time;
    float high_decay_ratio;
    float room_gain;
    float reflections_gain;
    float reverb_gain;
    float diffusion;
    float reflections_delay;
    float reverb_delay;
    float density;
    float dry_gain;
    uint8_t status;
};

struct PACKED limiter_parameter {
    struct channel_ports ports;
    uint32_t reserved[5];
    float attack;
    float release;
    float threshold;
    float in_gain;
    float out_gain;
    int32_t delay_samples;
    int32_t delay_samples_max;
    uint8_t status;
    uint8_t statistics_enabled;
    uint8_t statistics_reset;
};

struct PACKED compressor_parameter {
    struct channel_ports ports;
    uint32_t reserved0;
    float threshold;
    float ratio;
    uint32_t reserved1[2];
    float detector;
    float attack;
    float release;
    float out_gain;
    uint8_t status;
    uint8_t makeup_enabled;
    uint8_t statistics_enabled;
    uint8_t statistics_reset;
};

struct PACKED limiter_result {
    float input_peak[CHANNELS];
    float gain_minimum[CHANNELS];
};

struct PACKED compressor_result {
    float mean_maximum;
    float gain_minimum;
    float last_samples[CHANNELS];
};

struct PACKED effect_input {
    uint8_t type;
    uint8_t is_new;
    uint8_t enabled;
    uint8_t reserved0;
    uint32_t mix_id;
    uint64_t buffer_address;
    uint64_t buffer_size;
    uint32_t order;
    uint32_t reserved1;
    union {
        uint8_t bytes[EFFECT_PARAMETER_SIZE];
        struct channel_ports ports;
        struct buffer_mix_parameter buffer_mix;
        struct ring_parameter ring;
        struct biquad_fixed_parameter biquad_fixed;
        struct biquad_float_parameter biquad_float;
        struct delay_parameter delay;
        struct reverb_parameter reverb;
        struct field_parameter field;
        struct limiter_parameter limiter;
        struct compressor_parameter compressor;
    };
};
