#pragma once

#include <math.h>
#include <stdint.h>

static inline float fixed(int32_t value)
{
    return (float) value / 16384;
}

static inline float usable_rate(float kilohertz)
{
    return fminf(fmaxf(kilohertz, 8), 192);
}

static inline float fixed_rate(int32_t rate)
{
    float value = fixed(rate);
    return usable_rate(value >= 1000 ? value / 1000 : value);
}

static inline float power_of_ten(float exponent)
{
    if (exponent >= 0) {
        return 1;
    }
    return exponent <= -5.3f ? 0 : powf(10, exponent);
}
