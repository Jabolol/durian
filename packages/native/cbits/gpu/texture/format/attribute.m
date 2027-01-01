#include "gpu/gpu.h"
#import "gpu/texture/format.h"

#define SIZE_BGRA8    0x0a
#define SIZE_RGB10A2  0x30
#define SIZE_RG11B10F 0x31

static const uint8_t widths[0x40][4] = {
    [0x01] = {32, 32, 32, 32},
    [0x02] = {32, 32, 32},
    [0x03] = {16, 16, 16, 16},
    [0x04] = {32, 32},
    [0x05] = {16, 16, 16},
    [0x0a] = {8, 8, 8, 8},
    [0x0f] = {16, 16},
    [0x12] = {32},
    [0x13] = {8, 8, 8},
    [0x18] = {8, 8},
    [0x1b] = {16},
    [0x1d] = {8},
    [0x2f] = {8, 8, 8, 8},
    [SIZE_RGB10A2] = {10, 10, 10, 2},
    [SIZE_RG11B10F] = {11, 11, 10},
    [0x32] = {8, 8},
    [0x33] = {8, 8, 8, 8},
    [0x34] = {8},
};

static const uint8_t formats[2][3][NUMBER_COUNT] = {
    {
        {0, MTLVertexFormatCharNormalized, MTLVertexFormatUCharNormalized,
            MTLVertexFormatChar, MTLVertexFormatUChar, MTLVertexFormatUChar,
            MTLVertexFormatChar},
        {0, MTLVertexFormatShortNormalized, MTLVertexFormatUShortNormalized,
            MTLVertexFormatShort, MTLVertexFormatUShort, MTLVertexFormatUShort,
            MTLVertexFormatShort, MTLVertexFormatHalf},
        {0, 0, 0, MTLVertexFormatInt, MTLVertexFormatUInt, MTLVertexFormatUInt,
            MTLVertexFormatInt, MTLVertexFormatFloat},
    },
    {
        {0, MTLVertexFormatChar2Normalized, MTLVertexFormatUChar2Normalized,
            MTLVertexFormatChar2, MTLVertexFormatUChar2, MTLVertexFormatUChar2,
            MTLVertexFormatChar2},
        {0, MTLVertexFormatShort2Normalized, MTLVertexFormatUShort2Normalized,
            MTLVertexFormatShort2, MTLVertexFormatUShort2,
            MTLVertexFormatUShort2, MTLVertexFormatShort2,
            MTLVertexFormatHalf2},
        {0, 0, 0, MTLVertexFormatInt2, MTLVertexFormatUInt2,
            MTLVertexFormatUInt2, MTLVertexFormatInt2, MTLVertexFormatFloat2},
    },
};

static bool is_reversed(uint32_t attribute)
{
    return bits(attribute, 21, 9) == (SIZE_BGRA8 | NUMBER_UNORM << 6)
        && bits(attribute, 31, 1);
}

MTLVertexFormat format_attribute(uint32_t attribute)
{
    if (is_reversed(attribute)) {
        return MTLVertexFormatUChar4Normalized_BGRA;
    }

    uint32_t size = bits(attribute, 21, 6);
    uint32_t number = bits(attribute, 27, 3);
    if (size == SIZE_RGB10A2) {
        return number == NUMBER_SNORM ? MTLVertexFormatInt1010102Normalized
            : number == NUMBER_UNORM  ? MTLVertexFormatUInt1010102Normalized
                                      : MTLVertexFormatInvalid;
    }
    if (size == SIZE_RG11B10F) {
        return number == NUMBER_FLOAT ? MTLVertexFormatFloatRG11B10
                                      : MTLVertexFormatInvalid;
    }

    const uint8_t *width = widths[size];
    uint32_t format = formats[width[1] != 0][width[0] / 16][number];
    return width[0] && format ? format + !!width[2] + !!width[3] : 0;
}

static enum fetch_form fetch_form(uint32_t type, uint32_t width)
{
    switch (type) {
        case NUMBER_SNORM: return FETCH_SIGNED_LIMITED;
        case NUMBER_UNORM:
        case NUMBER_USCALED: return FETCH_UNSIGNED;
        case NUMBER_SINT: return FETCH_SINT;
        case NUMBER_UINT: return FETCH_UINT;
        case NUMBER_SSCALED: return FETCH_SIGNED;
        default: return width == 32 ? FETCH_REAL : FETCH_HALF;
    }
}

static float fetch_scale(uint32_t type, uint32_t width)
{
    switch (type) {
        case NUMBER_SNORM: return (float) ((1ull << width) / 2 - 1);
        case NUMBER_UNORM: return (float) ((1ull << width) - 1);
        default: return 1;
    }
}

struct fetch format_fetch(uint32_t attribute)
{
    uint32_t size = bits(attribute, 21, 6);
    uint32_t type = bits(attribute, 27, 3);
    struct fetch fetch = {
        .form = fetch_form(type, widths[size][0]),
    };
    uint32_t shift = 0;
    for (uint32_t i = 0; i < 4; i++) {
        uint8_t width = widths[size][i];
        fetch.widths[i] = width;
        fetch.shifts[i] = (uint8_t) shift;
        fetch.moves[i] = width && width < 16 ? (uint8_t) (15 - width) : 0;
        fetch.scales[i] = fetch_scale(type, width);
        shift += width;
    }
    if (is_reversed(attribute)) {
        fetch.shifts[0] = 16;
        fetch.shifts[2] = 0;
    }

    return fetch;
}
