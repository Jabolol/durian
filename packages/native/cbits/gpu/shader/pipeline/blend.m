#include <string.h>

#include "gpu/command/maxwell.h"
#import "gpu/shader/pipeline.h"

#define BLEND_WORDS 7

static MTLBlendOperation blend_operation(uint32_t value)
{
    switch (value) {
        case 2:
        case 0x800a: return MTLBlendOperationSubtract;
        case 3:
        case 0x800b: return MTLBlendOperationReverseSubtract;
        case 4:
        case 0x8007: return MTLBlendOperationMin;
        case 5:
        case 0x8008: return MTLBlendOperationMax;
        default: return MTLBlendOperationAdd;
    }
}

static uint32_t factor_index(uint32_t value)
{
    switch (value) {
        case 0x02 ... 0x13: return value;
        case 0x4001: return 0x02;
        case 0x4300 ... 0x4308: return value - 0x4300 + 0x03;
        case 0xc001 ... 0xc002: return value - 0xc001 + 0x0e;
        case 0xc003 ... 0xc004: return value - 0xc003 + 0x14;
        case 0xc900 ... 0xc903: return value - 0xc900 + 0x10;
        default: return 0;
    }
}

static uint32_t blend_factor(uint32_t value)
{
    static const uint8_t factors[] = {MTLBlendFactorZero, 0, MTLBlendFactorOne,
        MTLBlendFactorSourceColor, MTLBlendFactorOneMinusSourceColor,
        MTLBlendFactorSourceAlpha, MTLBlendFactorOneMinusSourceAlpha,
        MTLBlendFactorDestinationAlpha, MTLBlendFactorOneMinusDestinationAlpha,
        MTLBlendFactorDestinationColor, MTLBlendFactorOneMinusDestinationColor,
        MTLBlendFactorSourceAlphaSaturated, 0, 0, MTLBlendFactorBlendColor,
        MTLBlendFactorOneMinusBlendColor, MTLBlendFactorSource1Color,
        MTLBlendFactorOneMinusSource1Color, MTLBlendFactorSource1Alpha,
        MTLBlendFactorOneMinusSource1Alpha, MTLBlendFactorBlendAlpha,
        MTLBlendFactorOneMinusBlendAlpha};
    return factors[factor_index(value)];
}

static uint32_t write_mask(const uint32_t *registers, uint32_t index)
{
    uint32_t from = registers[THREED_SHARED_WRITE_MASK] & 1 ? 0 : index;
    uint32_t mask = registers[THREED_WRITE_MASK + from];
    return (mask & 1) << 3 | bits(mask, 4, 1) << 2 | bits(mask, 8, 1) << 1
        | bits(mask, 12, 1);
}

uint32_t blend_pack(const uint32_t *registers, uint32_t index)
{
    uint32_t mask = write_mask(registers, index);
    if (!(registers[THREED_BLEND_ENABLE + index] & 1)) {
        return mask;
    }

    uint32_t blend[BLEND_WORDS];
    if (registers[THREED_BLEND_PER_TARGET] & 1) {
        memcpy(
            blend, registers + THREED_BLEND_TARGET + 8 * index, sizeof(blend));
    } else {
        memcpy(blend, registers + THREED_BLEND_SEPARATE, sizeof(blend));
        blend[BLEND_WORDS - 1] = registers[THREED_BLEND_ALPHA_TARGET];
    }
    if (!(blend[0] & 1)) {
        memcpy(&blend[4], &blend[1], 3 * sizeof(uint32_t));
    }

    return mask | 1u << 4 | (uint32_t) blend_operation(blend[1]) << 5
        | blend_factor(blend[2]) << 8 | blend_factor(blend[3]) << 13
        | (uint32_t) blend_operation(blend[4]) << 18
        | blend_factor(blend[5]) << 21 | blend_factor(blend[6]) << 26;
}

void blend_apply(MTL4RenderPipelineColorAttachmentDescriptor *color,
    MTLPixelFormat pixel, uint32_t blend)
{
    color.pixelFormat = pixel;
    color.writeMask = blend & 0xf;
    if (!(blend >> 4 & 1)) {
        return;
    }

    color.blendingState = MTL4BlendStateEnabled;
    color.rgbBlendOperation = (MTLBlendOperation) bits(blend, 5, 3);
    color.sourceRGBBlendFactor = (MTLBlendFactor) bits(blend, 8, 5);
    color.destinationRGBBlendFactor = (MTLBlendFactor) bits(blend, 13, 5);
    color.alphaBlendOperation = (MTLBlendOperation) bits(blend, 18, 3);
    color.sourceAlphaBlendFactor = (MTLBlendFactor) bits(blend, 21, 5);
    color.destinationAlphaBlendFactor = (MTLBlendFactor) bits(blend, 26, 5);
}
