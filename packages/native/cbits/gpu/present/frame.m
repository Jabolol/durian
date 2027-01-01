#include "durian/kernel/memory.h"
#import "gpu/present/present.h"
#import "gpu/texture/texture.h"

static uint64_t refresh;

static struct image describe(const struct durian_surface *surface)
{
    struct image image = image_flat(format_surface(surface->format),
        surface->width, surface->height, surface->block_height_log2 << 4);
    if (surface->block_height_log2 == DURIAN_LAYOUT_PITCH) {
        image.pitch = surface->stride * image.format.texel.bytes;
    }
    image_measure(&image);

    return image;
}

static void show(const struct durian_surface *surface, id<MTLTexture> source)
{
    refresh = metal.smooth ? surface->refresh : 0;
    if (refresh) {
        project(surface, source, surface->show_at, true);
    }
    project(surface, source, surface->show_at + refresh, false);
}

void backend_present(const struct durian_surface *surface)
{
    @autoreleasepool {
        struct image image = describe(surface);
        if (!durian_memory_offset(surface->guest_address, &image.offset)) {
            gpu_report(
                "the surface at %#llx is not mapped", surface->guest_address);
            return;
        }

        address_include(image.offset, image.size);
        backend_begin();
        pass_end();
        struct placement found = texture_find(&image, false);
        texture_refresh(found.texture, found.level, 1, false);
        id<MTLTexture> source =
            placement_view(found, &image, MTLTextureSwizzleChannelsDefault);
        found.texture->shown = true;
        show(surface, source);
        metal.frames++;
    }
}

void backend_end_frame(void)
{
    if (!metal.smooth || !metal.finishing) {
        return;
    }

    @autoreleasepool {
        metal.finishing = false;
        pass_end();
        metal_end_compute();
        metal_record();
        packet_next(ORDER_TWEEN)->flag = refresh > 0;
        metal_end_frame();
    }
}
