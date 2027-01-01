#import "gpu/texture/format.h"

#include "gpu/gpu.h"

static const struct format colors[0x100] = {
    [0x40] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Unorm},
    [0x41] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Float},
    [0x42] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatR32Float},
    [0x43] = {{2, 2, 1, 1}, .pixel = MTLPixelFormatRG8Unorm},
    [0x44] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Unorm},
    [0x45] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Float},
    [0x46] = {{8, 2, 1, 1}, .pixel = MTLPixelFormatRG32Float},
    [0xc0] = {{16, 4, 1, 1}, .pixel = MTLPixelFormatRGBA32Float},
    [0xc1] = {{16, 4, 1, 1}, .pixel = MTLPixelFormatRGBA32Sint,
        COMPONENT_SINT},
    [0xc2] = {{16, 4, 1, 1}, .pixel = MTLPixelFormatRGBA32Uint,
        COMPONENT_UINT},
    [0xc3] = {{16, 3, 1, 1}, .pixel = MTLPixelFormatRGBA32Float},
    [0xc4] = {{16, 3, 1, 1}, .pixel = MTLPixelFormatRGBA32Sint,
        COMPONENT_SINT},
    [0xc5] = {{16, 3, 1, 1}, .pixel = MTLPixelFormatRGBA32Uint,
        COMPONENT_UINT},
    [0xc6] = {{8, 4, 1, 1}, .pixel = MTLPixelFormatRGBA16Unorm},
    [0xc7] = {{8, 4, 1, 1}, .pixel = MTLPixelFormatRGBA16Snorm},
    [0xc8] = {{8, 4, 1, 1}, .pixel = MTLPixelFormatRGBA16Sint, COMPONENT_SINT},
    [0xc9] = {{8, 4, 1, 1}, .pixel = MTLPixelFormatRGBA16Uint, COMPONENT_UINT},
    [0xca] = {{8, 4, 1, 1}, .pixel = MTLPixelFormatRGBA16Float},
    [0xcb] = {{8, 2, 1, 1}, .pixel = MTLPixelFormatRG32Float},
    [0xcc] = {{8, 2, 1, 1}, .pixel = MTLPixelFormatRG32Sint, COMPONENT_SINT},
    [0xcd] = {{8, 2, 1, 1}, .pixel = MTLPixelFormatRG32Uint, COMPONENT_UINT},
    [0xce] = {{8, 3, 1, 1}, .pixel = MTLPixelFormatRGBA16Float},
    [0xcf] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatBGRA8Unorm},
    [0xd0] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatBGRA8Unorm_sRGB},
    [0xd1] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGB10A2Unorm},
    [0xd2] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGB10A2Uint,
        COMPONENT_UINT},
    [0xd5] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGBA8Unorm},
    [0xd6] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGBA8Unorm_sRGB},
    [0xd7] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGBA8Snorm},
    [0xd8] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGBA8Sint, COMPONENT_SINT},
    [0xd9] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatRGBA8Uint, COMPONENT_UINT},
    [0xda] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Unorm},
    [0xdb] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Snorm},
    [0xdc] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Sint, COMPONENT_SINT},
    [0xdd] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Uint, COMPONENT_UINT},
    [0xde] = {{4, 2, 1, 1}, .pixel = MTLPixelFormatRG16Float},
    [0xdf] = {{4, 4, 1, 1}, .pixel = MTLPixelFormatBGR10A2Unorm},
    [0xe0] = {{4, 3, 1, 1}, .pixel = MTLPixelFormatRG11B10Float},
    [0xe3] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatR32Sint, COMPONENT_SINT},
    [0xe4] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatR32Uint, COMPONENT_UINT},
    [0xe5] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatR32Float},
    [0xe6] = {{4, 3, 1, 1}, .pixel = MTLPixelFormatBGRA8Unorm},
    [0xe7] = {{4, 3, 1, 1}, .pixel = MTLPixelFormatBGRA8Unorm_sRGB},
    [0xe8] = {{2, 3, 1, 1}, .pixel = MTLPixelFormatB5G6R5Unorm},
    [0xe9] = {{2, 4, 1, 1}, .pixel = MTLPixelFormatBGR5A1Unorm},
    [0xea] = {{2, 2, 1, 1}, .pixel = MTLPixelFormatRG8Unorm},
    [0xeb] = {{2, 2, 1, 1}, .pixel = MTLPixelFormatRG8Snorm},
    [0xec] = {{2, 2, 1, 1}, .pixel = MTLPixelFormatRG8Sint, COMPONENT_SINT},
    [0xed] = {{2, 2, 1, 1}, .pixel = MTLPixelFormatRG8Uint, COMPONENT_UINT},
    [0xee] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Unorm},
    [0xef] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Snorm},
    [0xf0] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Sint, COMPONENT_SINT},
    [0xf1] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Uint, COMPONENT_UINT},
    [0xf2] = {{2, 1, 1, 1}, .pixel = MTLPixelFormatR16Float},
    [0xf3] = {{1, 1, 1, 1}, .pixel = MTLPixelFormatR8Unorm},
    [0xf4] = {{1, 1, 1, 1}, .pixel = MTLPixelFormatR8Snorm},
    [0xf5] = {{1, 1, 1, 1}, .pixel = MTLPixelFormatR8Sint, COMPONENT_SINT},
    [0xf6] = {{1, 1, 1, 1}, .pixel = MTLPixelFormatR8Uint, COMPONENT_UINT},
    [0xf7] = {{1, 1, 1, 1}, .pixel = MTLPixelFormatA8Unorm},
    [0xf8] = {{2, 3, 1, 1}, .pixel = MTLPixelFormatBGR5A1Unorm},
    [0xf9] = {{4, 3, 1, 1}, .pixel = MTLPixelFormatRGBA8Unorm},
    [0xfa] = {{4, 3, 1, 1}, .pixel = MTLPixelFormatRGBA8Unorm_sRGB},
    [0xff] = {{4, 1, 1, 1}, .pixel = MTLPixelFormatR32Float},
};

struct format format_color_target(uint32_t value)
{
    return colors[value & 0xff];
}

struct format format_surface(uint32_t value)
{
    switch (value) {
        case DURIAN_SURFACE_RGB565: return format_color_target(0xe8);
        case DURIAN_SURFACE_BGRA8: return format_color_target(0xcf);
        default: return format_color_target(0xd5);
    }
}
