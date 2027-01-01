#import "gpu/tween/private.h"

#define SIGHT_LIMIT 0x10000
#define SIGHT_TABLE 0x20000
#define BASE_TABLE  0x4000

struct sight {
    const void *base;
    struct sight *next;
    uint32_t generation;
    __strong id<MTLTexture> original;
    __strong id<MTLTexture> view;
};

static struct {
    struct sight list[SIGHT_LIMIT];
    struct entry table[SIGHT_TABLE];
    struct sight *bases[BASE_TABLE];
    uint32_t count;
} sights;

static struct sight **sights_of(const void *base)
{
    return &sights.bases[mix((uintptr_t) base, 0) % BASE_TABLE];
}

void sights_remove(const void *base)
{
    struct sight **link = sights_of(base);
    while (*link) {
        struct sight *sight = *link;
        if (sight->base == base) {
            *link = sight->next;
            twin_bury(sight->view);
            *sight = (struct sight) {0};
        } else {
            link = &sight->next;
        }
    }
}

static struct sight *sight_at(uint64_t resource)
{
    uint32_t place = find(sights.table, SIGHT_TABLE, resource)->place;
    struct sight *sight = place ? &sights.list[place - 1] : NULL;
    return sight && sight->base ? sight : NULL;
}

void sight_add(id<MTLTexture> view)
{
    uint64_t resource = view.gpuResourceID._impl;
    struct entry *entry = find(sights.table, SIGHT_TABLE, resource);
    if (!entry->place) {
        if (sights.count == SIGHT_LIMIT) {
            gpu_report("too many texture views for the frames in between");
            return;
        }
        *entry = (struct entry) {resource, ++sights.count};
    }

    struct sight *sight = &sights.list[entry->place - 1];
    if (sight->base) {
        return;
    }

    const void *base = (__bridge const void *) base_of(view);
    struct sight **link = sights_of(base);
    *sight = (struct sight) {
        .base = base,
        .next = *link,
        .original = view,
    };
    *link = sight;
}

static id<MTLTexture> view_like(
    id<MTLTexture> original, id<MTLTexture> texture)
{
    bool cube = original.textureType == MTLTextureTypeCube
        || original.textureType == MTLTextureTypeCubeArray;
    return [texture
        newTextureViewWithPixelFormat:original.pixelFormat
                          textureType:original.textureType
                               levels:NSMakeRange(original.parentRelativeLevel,
                                          original.mipmapLevelCount)
                               slices:NSMakeRange(original.parentRelativeSlice,
                                          original.arrayLength
                                              * (cube ? 6 : 1))
                              swizzle:original.swizzle];
}

id<MTLTexture> twin_view(uint64_t resource)
{
    struct sight *sight = sight_at(resource);
    if (!sight || sight->generation == twin_generation) {
        return sight ? sight->view : nil;
    }

    sight->generation = twin_generation;
    struct twin *twin = twin_of(sight->base);
    id<MTLTexture> texture = twin ? twin->texture : nil;
    if (!texture || sight->view.parentTexture != texture) {
        twin_bury(sight->view);
        sight->view = view_like(sight->original, texture);
    }
    return sight->view;
}

MTLResourceID twin_resource(MTLResourceID texture)
{
    id<MTLTexture> view = twin_view(texture._impl);
    return view ? view.gpuResourceID : texture;
}

id<MTLTexture> tween_texture(id<MTLTexture> texture)
{
    uint64_t real = texture.gpuResourceID._impl;
    struct sight *sight = sight_at(real);
    struct twin *twin = sight ? twin_of(sight->base) : NULL;
    if (!twin || twin->stale) {
        return texture;
    }

    twin->screen = true;
    twin->waiting = false;
    id<MTLTexture> view = twin_view(real);
    return view ? view : texture;
}
