#import "gpu/texture/binding/header.h"

static const uint8_t types[][2] = {
    [DIMENSION_LINE] = {MTLTextureType2D, MTLTextureType2DArray},
    [DIMENSION_PLANE] = {MTLTextureType2D, MTLTextureType2DArray},
    [DIMENSION_VOLUME] = {MTLTextureType3D, MTLTextureType3D},
    [DIMENSION_CUBE] = {MTLTextureTypeCube, MTLTextureTypeCubeArray},
    [DIMENSION_TEXELS] = {MTLTextureType2D, MTLTextureType2DArray},
    [DIMENSION_SAMPLES] = {MTLTextureType2DMultisample,
        MTLTextureType2DMultisampleArray},
};

static MTLResourceID texel_buffer(struct header *header, bool written)
{
    MTLTextureUsage usage =
        MTLTextureUsageShaderRead | (written ? MTLTextureUsageShaderWrite : 0);
    if (header->texels && header->texels_base == metal.ram_base
        && (header->texels.usage & usage) == usage) {
        return header->texels.gpuResourceID;
    }

    const struct image *image = &header->image;
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        textureBufferDescriptorWithPixelFormat:image->format.pixel
                                         width:image->width
                               resourceOptions:metal.ram.resourceOptions
                                         usage:usage];
    metal_discard(header->texels);
    header->texels =
        [metal.ram newTextureWithDescriptor:descriptor
                                     offset:image->offset - metal.ram_offset
                                bytesPerRow:(NSUInteger) image->width
            * image->format.texel.bytes];
    header->texels_base = metal.ram_base;
    if (!header->texels) {
        gpu_report("no texel buffer of format %u", image->format.pixel);
        return (MTLResourceID) {0};
    }

    packet_object(ORDER_ADOPT, header->texels);
    return header->texels.gpuResourceID;
}

static MTLPixelFormat plain_format(MTLPixelFormat pixel)
{
    switch (pixel) {
        case MTLPixelFormatRGBA8Unorm_sRGB: return MTLPixelFormatRGBA8Unorm;
        case MTLPixelFormatBGRA8Unorm_sRGB: return MTLPixelFormatBGRA8Unorm;
        default: return pixel;
    }
}

static bool fits(uint32_t dimension, const struct image *image)
{
    return (image->depth > 1) == (dimension == DIMENSION_VOLUME)
        && (image->samples > 1) == (dimension == DIMENSION_SAMPLES)
        && (dimension != DIMENSION_CUBE
            || (image->layers >= 6 && image->width == image->height));
}

static MTLResourceID view_for(
    const struct header *header, const struct durian_shader_texture *use)
{
    const struct image *whole = &header->texture->image;
    const struct format *format = &header->image.format;
    uint32_t dimension = use->dimension;
    bool layered = use->layered && dimension != DIMENSION_VOLUME;
    if (header->image.samples > 1 && dimension != DIMENSION_VOLUME
        && dimension != DIMENSION_CUBE && dimension != DIMENSION_SAMPLES) {
        dimension = DIMENSION_SAMPLES;
        layered = false;
    }
    if (!fits(dimension, whole)) {
        gpu_report("no view of dimension %u on %ux%ux%u, %u layers", dimension,
            whole->width, whole->height, whole->depth, whole->layers);
        return (MTLResourceID) {0};
    }

    struct view view = {
        .pixel = plain_format(format->pixel),
        .type = types[dimension][layered],
        .swizzle = MTLTextureSwizzleChannelsDefault,
        .level = (uint16_t) header->level,
        .levels = 1,
        .layer = (uint16_t) header->layer,
        .layers = dimension == DIMENSION_CUBE ? 6 : 1,
    };
    if (layered) {
        view.layers = (uint16_t) header->view_layers;
    }
    if (use->access == ACCESS_SAMPLED) {
        view.pixel = format->pixel;
        view.swizzle = format_swizzle(format, header->words.at[0]);
        view.levels = (uint16_t) header->view_levels;
    }
    return texture_view(header->texture, view).gpuResourceID;
}

static void follow(struct header *header, bool written)
{
    if (!header->generation
        || header->generation != header->texture->generation) {
        struct placement place = texture_find(&header->image, false);
        header->texture = place.texture;
        header->level = place.level + header->first_level;
        header->layer = place.layer + header->first_layer;
    }

    struct texture *texture = header->texture;
    if (written) {
        texture_allow(texture, MTLTextureUsageShaderWrite);
    }
    if (header->generation != texture->generation) {
        header->generation = texture->generation;
        header->identified = 0;
    }
    texture_refresh(texture, header->level, header->view_levels, false);
    if (written) {
        texture_written(texture, header->level);
    }
}

MTLResourceID header_identity(
    struct header *header, const struct durian_shader_texture *use)
{
    bool written = use->access >= ACCESS_WRITE;
    if (!header->valid
        || (header->buffer && use->dimension != DIMENSION_TEXELS)) {
        return (MTLResourceID) {0};
    }
    if (header->buffer) {
        return texel_buffer(header, written);
    }

    follow(header, written);
    uint32_t kind = (uint32_t) use->dimension | (uint32_t) use->layered << 3
        | (uint32_t) (use->access != ACCESS_SAMPLED) << 4;
    if (!(header->identified >> kind & 1)) {
        header->identified |= 1u << kind;
        header->identities[kind] = view_for(header, use);
    }

    return header->identities[kind];
}
