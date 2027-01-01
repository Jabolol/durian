#import "gpu/texture/transfer/transfer.h"

struct swizzle {
    uint64_t slice_stride;
    uint32_t block_height;
    uint32_t block_depth;
    uint32_t gobs;
    uint32_t line;
    uint32_t lines;
    uint32_t volume;
};

struct depth_layout {
    uint32_t packing;
    uint32_t packed_line;
    uint32_t depth_line;
    uint32_t stencil_line;
};

static struct {
    __strong id<MTLComputePipelineState> swizzle[2];
    __strong id<MTLComputePipelineState> convert[2];
} kernels;

void textures_create(void)
{
    kernels.swizzle[false] = metal_kernel(@"tiled_to_linear");
    kernels.swizzle[true] = metal_kernel(@"linear_to_tiled");
    kernels.convert[false] = metal_kernel(@"unpack_depth");
    kernels.convert[true] = metal_kernel(@"pack_depth");
}

static void swizzle(const struct texture *texture, uint32_t index,
    const struct staged *staged, bool storing)
{
    const struct image *image = &texture->image;
    const struct level *level = &texture->parts[index].level;
    struct swizzle parameters = {
        .slice_stride = image->layer_stride,
        .block_height = level->block_height,
        .block_depth = level->block_depth,
        .gobs = level->gobs,
        .line = staged->packed.line / 16,
        .lines = level->rows,
        .volume = image->depth > 1,
    };
    const uint64_t addresses[] = {
        metal.ram_base + image->offset + level->offset,
        staged->packed.block.address};
    metal_dispatch(kernels.swizzle[storing], addresses, 2, &parameters,
        sizeof(parameters),
        MTLSizeMake(parameters.line, level->rows,
            (NSUInteger) level->depth * image->layers));
}

static void convert(const struct texture *texture, uint32_t index,
    const struct staged *staged, bool storing)
{
    const struct image *image = &texture->image;
    const struct level *level = &texture->parts[index].level;
    struct depth_layout parameters = {
        .packing = image->format.packing,
        .packed_line = staged->packed.line / 4,
        .depth_line = staged->depth.line / 4,
        .stencil_line = staged->stencil.line,
    };
    const uint64_t addresses[] = {staged->packed.block.address,
        staged->depth.block.address, staged->stencil.block.address};
    metal_dispatch(kernels.convert[storing], addresses, 3, &parameters,
        sizeof(parameters),
        MTLSizeMake(level->columns,
            (NSUInteger) level->rows * level->depth * image->layers, 1));
}

static void copy_plane(const struct texture *texture, uint32_t index,
    const struct plane *plane, MTLBlitOption option, bool storing)
{
    const struct level *level = &texture->parts[index].level;
    struct blit blit = {
        .buffer = plane->block.buffer,
        .texture = texture->metal,
        .offset = plane->block.offset,
        .line = plane->line,
        .rows = level->rows,
        .width = level->width,
        .height = level->height,
        .depth = (uint16_t) level->depth,
        .level = (uint8_t) index,
        .option = (uint8_t) option,
    };
    for (; blit.slice < texture->image.layers; blit.slice++) {
        packet_next(storing ? ORDER_DRAIN : ORDER_FILL)->blit = blit;
        blit.offset += (uint64_t) plane->line * blit.rows;
    }
}

static void copy_level(const struct texture *texture, uint32_t level,
    const struct staged *staged, bool storing)
{
    const struct format *format = &texture->image.format;
    bool converted = is_converted(&texture->image);
    bool split =
        converted && format->pixel == MTLPixelFormatDepth32Float_Stencil8;
    copy_plane(texture, level, converted ? &staged->depth : &staged->packed,
        split ? MTLBlitOptionDepthFromDepthStencil : MTLBlitOptionNone,
        storing);
    if (split) {
        copy_plane(texture, level, &staged->stencil,
            MTLBlitOptionStencilFromDepthStencil, storing);
    }
}

void texture_load(const struct texture *texture, uint32_t mask, bool early)
{
    struct staged staged[LEVEL_LIMIT];
    bool linear = is_linear(&texture->image);
    texture_stage(texture, mask, staged);
    if (early) {
        metal_prelude(true);
    } else {
        metal_barrier();
    }
    for (uint32_t rest = linear ? 0 : mask; rest; rest &= rest - 1) {
        uint32_t level = lowest(rest);
        swizzle(texture, level, &staged[level], false);
    }
    metal_barrier();
    if (is_converted(&texture->image)) {
        for (uint32_t rest = mask; rest; rest &= rest - 1) {
            uint32_t level = lowest(rest);
            convert(texture, level, &staged[level], false);
        }
        metal_barrier();
    }
    for (uint32_t rest = mask; rest; rest &= rest - 1) {
        uint32_t level = lowest(rest);
        copy_level(texture, level, &staged[level], false);
    }
    if (early) {
        metal_prelude(false);
    }
}

void texture_store(const struct texture *texture, uint32_t level)
{
    struct staged staged[LEVEL_LIMIT];
    texture_stage(texture, 1u << level, staged);
    metal_barrier();
    copy_level(texture, level, &staged[level], true);
    if (is_linear(&texture->image)) {
        return;
    }

    metal_barrier();
    if (is_converted(&texture->image)) {
        convert(texture, level, &staged[level], true);
        metal_barrier();
    }
    swizzle(texture, level, &staged[level], true);
}
