#include "audio/signal/signal.h"

static int32_t signed_nibble(uint8_t byte, uint32_t index)
{
    uint32_t nibble = index % 2 ? byte & 15 : byte >> 4;
    return (int32_t) (nibble ^ 8) - 8;
}

static int16_t saturate(int32_t value)
{
    int32_t least = value > INT16_MIN ? value : INT16_MIN;
    return (int16_t) (least < INT16_MAX ? least : INT16_MAX);
}

static void decode_frame(const uint8_t *frame, const int16_t *coefficients,
    uint32_t first, uint32_t count, int16_t history[2], int16_t *out)
{
    const int16_t *pair = coefficients + (frame[0] >> 4) % 8 * 2;
    int32_t scale = 2048 << (frame[0] & 15);
    int16_t newest = history[0];
    int16_t oldest = history[1];
    for (uint32_t i = 0; i < count; i++) {
        uint32_t index = first + i;
        int64_t sum = signed_nibble(frame[1 + index / 2], index) * scale;
        sum += pair[0] * (int64_t) newest + pair[1] * (int64_t) oldest;
        oldest = newest;
        newest = saturate((int32_t) ((sum + 1024) >> 11));
        out[i] = newest;
    }
    history[0] = newest;
    history[1] = oldest;
}

void durian_adpcm_decode(const uint8_t *frame, const int16_t *coefficients,
    uint32_t first, int16_t history[2], int16_t *out, uint32_t count)
{
    while (count) {
        uint32_t left = ADPCM_FRAME_SAMPLES - first;
        uint32_t taken = count < left ? count : left;
        decode_frame(frame, coefficients, first, taken, history, out);
        out += taken;
        count -= taken;
        frame += ADPCM_FRAME_BYTES;
        first = 0;
    }
}
