#import "gpu/texture/cache/cache.h"

static struct placement place_in(
    struct found found, const struct image *image, bool target)
{
    struct placement place = {0};
    for (uint32_t i = 0; i < found.count && !place.texture; i++) {
        const struct image *whole = &found.textures[i]->image;
        bool usable =
            !target || !whole->format.packing || image->format.packing;
        if (usable && image_place(whole, image, &place.level, &place.layer)) {
            place.texture = found.textures[i];
        }
    }

    return place;
}

static void replace(struct found found, const struct image *image)
{
    for (uint32_t i = 0; i < found.count; i++) {
        uint32_t level;
        uint32_t layer;
        struct texture *old = found.textures[i];
        if (texture_idle(old)
            || image_place(image, &old->image, &level, &layer)) {
            pass_end();
            texture_retire(old);
        }
    }
}

struct placement texture_find(const struct image *image, bool target)
{
    MTLTextureUsage usage = target ? MTLTextureUsageRenderTarget : 0;
    struct found found = buckets_collect(image_range(image));
    struct placement place = place_in(found, image, target);
    if (!place.texture) {
        replace(found, image);
        place = (struct placement) {texture_create(image, usage), 0, 0};
    }
    buckets_forget(found);
    if (target) {
        texture_allow(place.texture, usage);
        metal.finishing |= place.texture->shown;
    }

    return place;
}

bool texture_ahead(const struct image *image)
{
    struct found found = buckets_collect(image_range(image));
    buckets_forget(found);
    if (found.count || metal_is_writing(image->offset, image->size)) {
        return false;
    }

    MTLTextureUsage usage =
        image->format.texel.width > 1 ? 0 : MTLTextureUsageRenderTarget;
    texture_refresh(texture_create(image, usage), 0, image->levels, false);
    return true;
}
