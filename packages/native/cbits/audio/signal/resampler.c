#include "audio/signal/signal.h"

#include <arm_neon.h>
#include <math.h>

#define ONE          (1ull << 32)
#define WIDE_RATIO   (ONE * 4 / 3)
#define BESSEL_TERMS 32

static const double cutoffs[RESAMPLER_CURVES] = {1, 0.75, 0.5};

static double bessel(double x)
{
    double term = 1;
    double sum = 1;
    for (uint32_t i = 1; i < BESSEL_TERMS; i++) {
        term *= x / (2 * i);
        sum += term * term;
    }
    return sum;
}

static double kaiser(double distance, double width, double beta)
{
    double edge = 2 * distance / width;
    return fabs(edge) < 1 ? bessel(beta * sqrt(1 - edge * edge)) : 0;
}

static double sinc(double x)
{
    return x == 0 ? 1 : sin(M_PI * x) / (M_PI * x);
}

static void create_taps(
    int16_t *out, uint32_t taps, double cutoff, double beta, double phase)
{
    double weights[RESAMPLER_TAPS_HIGH];
    double sum = 0;
    for (uint32_t i = 0; i < taps; i++) {
        double distance = (double) i - (taps / 2 - 1) - phase;
        weights[i] = sinc(cutoff * distance) * kaiser(distance, taps, beta);
        sum += weights[i];
    }
    for (uint32_t i = 0; i < taps; i++) {
        out[i] = (int16_t) fmin(lrint(weights[i] / sum * 32768), INT16_MAX);
    }
}

void durian_resampler_create(struct resampler *resampler)
{
    for (uint32_t curve = 0; curve < RESAMPLER_CURVES; curve++) {
        for (uint32_t i = 0; i < RESAMPLER_PHASES; i++) {
            double phase = (i + 0.5) / RESAMPLER_PHASES;
            create_taps(resampler->normal[curve][i], RESAMPLER_TAPS,
                cutoffs[curve], 5, phase);
            create_taps(resampler->high[curve][i], RESAMPLER_TAPS_HIGH,
                cutoffs[curve], 7, phase);
        }
    }
}

static inline int32x4_t weigh(
    uint32_t width, const void *curve, const int16_t *in, uint64_t position)
{
    const int16_t *samples = in + (position >> 32);
    const int16_t (*normal)[RESAMPLER_TAPS] = curve;
    const int16_t (*high)[RESAMPLER_TAPS_HIGH] = curve;
    uint32_t phase = (uint32_t) position >> 25;
    if (width == RESAMPLER_TAPS) {
        return vmull_s16(vld1_s16(samples), vld1_s16(normal[phase]));
    }
    int16x8_t a = vld1q_s16(samples);
    int16x8_t b = vld1q_s16(high[phase]);
    int32x4_t low = vmull_s16(vget_low_s16(a), vget_low_s16(b));
    return vmlal_high_s16(low, a, b);
}

static inline __attribute__((always_inline)) void run(uint32_t width,
    const void *curve, const int16_t *in, uint64_t step, uint64_t position,
    float *out, uint32_t count)
{
    for (uint32_t i = 0; i < count; i += 4) {
        int32x4_t a = weigh(width, curve, in, position);
        int32x4_t b = weigh(width, curve, in, position + step);
        int32x4_t c = weigh(width, curve, in, position + step * 2);
        int32x4_t d = weigh(width, curve, in, position + step * 3);
        int32x4_t sums = vpaddq_s32(vpaddq_s32(a, b), vpaddq_s32(c, d));
        vst1q_f32(out + i, vcvtq_n_f32_s32(sums, 15));
        position += step * 4;
    }
}

static void run_low(const int16_t *in, uint64_t step, uint64_t position,
    float *out, uint32_t count)
{
    position += ONE / 2;
    for (uint32_t i = 0; i < count; i++) {
        out[i] = in[position >> 32];
        position += step;
    }
}

void durian_resampler_run(const struct resampler *resampler, uint8_t quality,
    const int16_t *in, uint64_t step, uint64_t position, float *out,
    uint32_t count)
{
    uint32_t curve = (step > ONE) + (step > WIDE_RATIO);
    if (quality == QUALITY_HIGH) {
        run(RESAMPLER_TAPS_HIGH, resampler->high[curve], in, step, position,
            out, count);
    } else if (quality == QUALITY_LOW) {
        run_low(in, step, position, out, count);
    } else {
        run(RESAMPLER_TAPS, resampler->normal[curve], in, step, position, out,
            count);
    }
}
