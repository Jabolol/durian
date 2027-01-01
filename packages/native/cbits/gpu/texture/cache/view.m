#import "gpu/texture/cache/cache.h"

#include <stdlib.h>
#include <string.h>

struct cached_view {
    struct view key;
    __strong id<MTLTexture> texture;
    struct cached_view *next;
};

void views_drop(struct texture *texture)
{
    while (texture->views) {
        struct cached_view *view = texture->views;
        texture->views = view->next;
        metal_discard(view->texture);
        view->texture = nil;
        free(view);
    }
}

static id<MTLTexture> make_view(
    const struct texture *texture, const struct view *view)
{
    id<MTLTexture> made = [texture->metal
        newTextureViewWithPixelFormat:view->pixel
                          textureType:view->type
                               levels:NSMakeRange(view->level, view->levels)
                               slices:NSMakeRange(view->layer, view->layers)
                              swizzle:view->swizzle];
    if (!made) {
        gpu_report("no view of format %u as %lu", texture->image.format.pixel,
            (unsigned long) view->pixel);
        return texture->metal;
    }

    return made;
}

id<MTLTexture> texture_view(struct texture *texture, struct view view)
{
    if (texture->image.format.packing) {
        view.pixel = texture->image.format.pixel;
    }
    for (struct cached_view *known = texture->views; known;
        known = known->next) {
        if (!memcmp(&known->key, &view, sizeof(view))) {
            return known->texture;
        }
    }

    struct cached_view *made = calloc(1, sizeof(*made));
    made->key = view;
    made->texture = make_view(texture, &view);
    made->next = texture->views;
    texture->views = made;
    if (metal.smooth) {
        packet_object(ORDER_VIEW, made->texture);
    }

    return made->texture;
}

id<MTLTexture> placement_view(struct placement place,
    const struct image *image, MTLTextureSwizzleChannels swizzle)
{
    return texture_view(place.texture,
        (struct view) {
            .pixel = image->format.pixel,
            .type = image_type(image),
            .swizzle = swizzle,
            .level = (uint16_t) place.level,
            .levels = 1,
            .layer = (uint16_t) place.layer,
            .layers = (uint16_t) image->layers,
        });
}
