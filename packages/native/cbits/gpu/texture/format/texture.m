#include "gpu/gpu.h"
#import "gpu/texture/format.h"

#define SIZE_COUNT 0x80
#define SIZE_ASTC  0x40
#define ASTC_STEP  (MTLPixelFormatASTC_4x4_LDR - MTLPixelFormatASTC_4x4_sRGB)

enum source {
    ZERO,
    ONE,
    RED,
    GREEN,
    BLUE,
    ALPHA,
};

struct texels {
    struct texel texel;
    uint8_t channels;
    uint16_t srgb;
    union {
        struct {
            uint16_t none;
            uint16_t snorm;
            uint16_t unorm;
            uint16_t sint;
            uint16_t uint;
            uint16_t scaled[2];
            uint16_t real;
        };
        uint16_t numbers[NUMBER_COUNT];
    };
};

static const struct format depths[SIZE_COUNT] = {
    [0x29] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatDepth32Float_Stencil8,
        .packing = DEPTH_HIGH_STENCIL_LOW},
    [0x2a] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatDepth32Float,
        .packing = DEPTH_LOW},
    [0x2b] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatDepth32Float_Stencil8,
        .packing = DEPTH_LOW_STENCIL_HIGH},
    [0x2f] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatDepth32Float,
        .packing = DEPTH_DIRECT},
    [0x30] = {{8, 1, 1, 1}, .pixel = MTLPixelFormatDepth32Float_Stencil8,
        .packing = DEPTH_FLOAT_STENCIL},
    [0x3a] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatDepth16Unorm,
        .packing = DEPTH_DIRECT},
};

static const struct texels sizes[SIZE_COUNT] = {
    [0x01] = {{16, 4, 1, 1}, .sint = MTLPixelFormatRGBA32Sint,
        .uint = MTLPixelFormatRGBA32Uint, .real = MTLPixelFormatRGBA32Float},
    [0x02] = {{12, 3, 1, 1}, .sint = MTLPixelFormatRGBA32Sint,
        .uint = MTLPixelFormatRGBA32Uint, .real = MTLPixelFormatRGBA32Float},
    [0x03] = {{8, 4, 1, 1}, .snorm = MTLPixelFormatRGBA16Snorm,
        .unorm = MTLPixelFormatRGBA16Unorm, .sint = MTLPixelFormatRGBA16Sint,
        .uint = MTLPixelFormatRGBA16Uint, .real = MTLPixelFormatRGBA16Float},
    [0x04] = {{8, 2, 1, 1}, .sint = MTLPixelFormatRG32Sint,
        .uint = MTLPixelFormatRG32Uint, .real = MTLPixelFormatRG32Float},
    [0x06] = {{8, 4, 4, 4}, .unorm = MTLPixelFormatETC2_RGB8,
        .srgb = MTLPixelFormatETC2_RGB8_sRGB},
    [0x08] = {{4, 4, 1, 1}, .snorm = MTLPixelFormatRGBA8Snorm,
        .unorm = MTLPixelFormatRGBA8Unorm,
        .srgb = MTLPixelFormatRGBA8Unorm_sRGB, .sint = MTLPixelFormatRGBA8Sint,
        .uint = MTLPixelFormatRGBA8Uint},
    [0x09] = {{4, 4, 1, 1}, .unorm = MTLPixelFormatRGB10A2Unorm,
        .uint = MTLPixelFormatRGB10A2Uint},
    [0x0a] = {{8, 4, 4, 4}, .unorm = MTLPixelFormatETC2_RGB8A1,
        .srgb = MTLPixelFormatETC2_RGB8A1_sRGB},
    [0x0b] = {{16, 4, 4, 4}, .unorm = MTLPixelFormatEAC_RGBA8,
        .srgb = MTLPixelFormatEAC_RGBA8_sRGB},
    [0x0c] = {{4, 2, 1, 1}, .snorm = MTLPixelFormatRG16Snorm,
        .unorm = MTLPixelFormatRG16Unorm, .sint = MTLPixelFormatRG16Sint,
        .uint = MTLPixelFormatRG16Uint, .real = MTLPixelFormatRG16Float},
    [0x0f] = {{4, 1, 1, 1}, .sint = MTLPixelFormatR32Sint,
        .uint = MTLPixelFormatR32Uint, .real = MTLPixelFormatR32Float},
    [0x10] = {{16, 4, 4, 4}, .real = MTLPixelFormatBC6H_RGBFloat},
    [0x11] = {{16, 4, 4, 4}, .real = MTLPixelFormatBC6H_RGBUfloat},
    [0x12] = {{2, 4, 1, 1}, .channels = CHANNELS_ABGR,
        .unorm = MTLPixelFormatABGR4Unorm},
    [0x13] = {{2, 4, 1, 1}, .unorm = MTLPixelFormatA1BGR5Unorm},
    [0x14] = {{2, 4, 1, 1}, .channels = CHANNELS_BGRA,
        .unorm = MTLPixelFormatBGR5A1Unorm},
    [0x15] = {{2, 4, 1, 1}, .channels = CHANNELS_BGRA,
        .unorm = MTLPixelFormatB5G6R5Unorm},
    [0x17] = {{16, 4, 4, 4}, .unorm = MTLPixelFormatBC7_RGBAUnorm,
        .srgb = MTLPixelFormatBC7_RGBAUnorm_sRGB},
    [0x18] = {{2, 2, 1, 1}, .snorm = MTLPixelFormatRG8Snorm,
        .unorm = MTLPixelFormatRG8Unorm, .srgb = MTLPixelFormatRG8Unorm_sRGB,
        .sint = MTLPixelFormatRG8Sint, .uint = MTLPixelFormatRG8Uint},
    [0x19] = {{8, 4, 4, 4}, .snorm = MTLPixelFormatEAC_R11Snorm,
        .unorm = MTLPixelFormatEAC_R11Unorm},
    [0x1a] = {{16, 4, 4, 4}, .snorm = MTLPixelFormatEAC_RG11Snorm,
        .unorm = MTLPixelFormatEAC_RG11Unorm},
    [0x1b] = {{2, 1, 1, 1}, .snorm = MTLPixelFormatR16Snorm,
        .unorm = MTLPixelFormatR16Unorm, .sint = MTLPixelFormatR16Sint,
        .uint = MTLPixelFormatR16Uint, .real = MTLPixelFormatR16Float},
    [0x1d] = {{1, 1, 1, 1}, .snorm = MTLPixelFormatR8Snorm,
        .unorm = MTLPixelFormatR8Unorm, .srgb = MTLPixelFormatR8Unorm_sRGB,
        .sint = MTLPixelFormatR8Sint, .uint = MTLPixelFormatR8Uint},
    [0x20] = {{4, 3, 1, 1}, .real = MTLPixelFormatRGB9E5Float},
    [0x21] = {{4, 3, 1, 1}, .real = MTLPixelFormatRG11B10Float},
    [0x24] = {{8, 4, 4, 4}, .unorm = MTLPixelFormatBC1_RGBA,
        .srgb = MTLPixelFormatBC1_RGBA_sRGB},
    [0x25] = {{16, 4, 4, 4}, .unorm = MTLPixelFormatBC2_RGBA,
        .srgb = MTLPixelFormatBC2_RGBA_sRGB},
    [0x26] = {{16, 4, 4, 4}, .unorm = MTLPixelFormatBC3_RGBA,
        .srgb = MTLPixelFormatBC3_RGBA_sRGB},
    [0x27] = {{8, 4, 4, 4}, .snorm = MTLPixelFormatBC4_RSnorm,
        .unorm = MTLPixelFormatBC4_RUnorm},
    [0x28] = {{16, 4, 4, 4}, .snorm = MTLPixelFormatBC5_RGSnorm,
        .unorm = MTLPixelFormatBC5_RGUnorm},
    [0x40] = {{16, 4, 4, 4}, .unorm = MTLPixelFormatASTC_4x4_LDR},
    [0x41] = {{16, 4, 5, 5}, .unorm = MTLPixelFormatASTC_5x5_LDR},
    [0x42] = {{16, 4, 6, 6}, .unorm = MTLPixelFormatASTC_6x6_LDR},
    [0x44] = {{16, 4, 8, 8}, .unorm = MTLPixelFormatASTC_8x8_LDR},
    [0x45] = {{16, 4, 10, 10}, .unorm = MTLPixelFormatASTC_10x10_LDR},
    [0x46] = {{16, 4, 12, 12}, .unorm = MTLPixelFormatASTC_12x12_LDR},
    [0x50] = {{16, 4, 5, 4}, .unorm = MTLPixelFormatASTC_5x4_LDR},
    [0x51] = {{16, 4, 6, 5}, .unorm = MTLPixelFormatASTC_6x5_LDR},
    [0x52] = {{16, 4, 8, 6}, .unorm = MTLPixelFormatASTC_8x6_LDR},
    [0x53] = {{16, 4, 10, 8}, .unorm = MTLPixelFormatASTC_10x8_LDR},
    [0x54] = {{16, 4, 12, 10}, .unorm = MTLPixelFormatASTC_12x10_LDR},
    [0x55] = {{16, 4, 8, 5}, .unorm = MTLPixelFormatASTC_8x5_LDR},
    [0x56] = {{16, 4, 10, 5}, .unorm = MTLPixelFormatASTC_10x5_LDR},
    [0x57] = {{16, 4, 10, 6}, .unorm = MTLPixelFormatASTC_10x6_LDR},
};

struct format format_depth_target(uint32_t value)
{
    static const uint8_t targets[0x20] = {
        [0x0a] = 0x2f,
        [0x13] = 0x3a,
        [0x14] = 0x29,
        [0x15] = 0x2a,
        [0x16] = 0x2b,
        [0x19] = 0x30,
    };
    return depths[targets[value & 0x1f]];
}

struct format format_texture(const uint32_t *header)
{
    static const uint8_t kinds[NUMBER_COUNT] = {
        [NUMBER_SINT] = COMPONENT_SINT,
        [NUMBER_UINT] = COMPONENT_UINT,
    };
    uint32_t size = bits(header[0], 0, 7);
    uint32_t number = bits(header[0], 7, 3);
    if (depths[size].pixel) {
        return depths[size];
    }

    struct texels texels = sizes[size];
    if (size >= SIZE_ASTC && texels.unorm) {
        texels.srgb = texels.unorm - ASTC_STEP;
        texels.real = texels.unorm + ASTC_STEP;
    }
    struct format format = {
        .texel = texels.texel,
        .pixel = texels.numbers[number],
        .kind = kinds[number],
        .channels = texels.channels,
        .srgb = number == NUMBER_UNORM ? texels.srgb : 0,
    };
    if (format.srgb && bits(header[4], 22, 1)) {
        format.pixel = format.srgb;
    }

    return format;
}

MTLTextureSwizzleChannels format_swizzle(
    const struct format *format, uint32_t header)
{
    static const uint8_t orders[][8] = {
        [CHANNELS_RGBA] = {ZERO, ALPHA, RED, GREEN, BLUE, ALPHA, ONE, ONE},
        [CHANNELS_BGRA] = {ZERO, ALPHA, BLUE, GREEN, RED, ALPHA, ONE, ONE},
        [CHANNELS_ABGR] = {ZERO, RED, ALPHA, BLUE, GREEN, RED, ONE, ONE},
        [CHANNELS_DEPTH] = {ZERO, RED, RED, RED, RED, RED, ONE, ONE},
    };
    const uint8_t *order =
        orders[format->packing ? CHANNELS_DEPTH : format->channels];
    return (MTLTextureSwizzleChannels) {
        order[bits(header, 19, 3)],
        order[bits(header, 22, 3)],
        order[bits(header, 25, 3)],
        order[bits(header, 28, 3)],
    };
}
