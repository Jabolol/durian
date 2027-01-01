#pragma once

#import <Metal/Metal.h>

enum depth_packing {
    DEPTH_NONE,
    DEPTH_DIRECT,
    DEPTH_LOW_STENCIL_HIGH,
    DEPTH_HIGH_STENCIL_LOW,
    DEPTH_LOW,
    DEPTH_FLOAT_STENCIL,
};

enum component_kind {
    COMPONENT_FLOAT,
    COMPONENT_SINT,
    COMPONENT_UINT,
};

enum channels {
    CHANNELS_RGBA,
    CHANNELS_BGRA,
    CHANNELS_ABGR,
    CHANNELS_DEPTH,
};

struct texel {
    uint8_t bytes;
    uint8_t components;
    uint8_t width;
    uint8_t height;
};

struct format {
    struct texel texel;
    uint16_t pixel;
    uint8_t kind;
    uint8_t packing;
    uint8_t channels;
    uint16_t srgb;
};

enum number {
    NUMBER_NONE,
    NUMBER_SNORM,
    NUMBER_UNORM,
    NUMBER_SINT,
    NUMBER_UINT,
    NUMBER_USCALED,
    NUMBER_SSCALED,
    NUMBER_FLOAT,
    NUMBER_COUNT,
};

enum fetch_form {
    FETCH_UINT,
    FETCH_SINT,
    FETCH_HALF,
    FETCH_UNSIGNED,
    FETCH_SIGNED_LIMITED,
    FETCH_SIGNED,
    FETCH_REAL,
};

struct fetch {
    uint64_t offset;
    uint32_t stride;
    uint32_t divisor;
    uint8_t shifts[4];
    uint8_t widths[4];
    uint32_t form;
    uint8_t moves[4];
    float scales[4];
};

struct format format_color_target(uint32_t value);
struct format format_depth_target(uint32_t value);
struct format format_texture(const uint32_t *header);
struct format format_surface(uint32_t value);
MTLVertexFormat format_attribute(uint32_t attribute);
struct fetch format_fetch(uint32_t attribute);
MTLTextureSwizzleChannels format_swizzle(
    const struct format *format, uint32_t header);
