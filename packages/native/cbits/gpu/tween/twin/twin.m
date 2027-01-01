#import "gpu/tween/private.h"

#include <assert.h>
#include <string.h>

#define TWIN_LIMIT  0x1000
#define TWIN_TABLE  0x4000
#define TWIN_IDLE   60
#define TWIN_STEADY 4

uint32_t twin_generation = 1;

static struct {
    struct twin list[TWIN_LIMIT];
    struct entry table[TWIN_TABLE];
    uint32_t count;
} twins;

static struct entry *entry_of(const void *base)
{
    return find(twins.table, TWIN_TABLE, (uintptr_t) base);
}

struct twin *twin_of(const void *base)
{
    uint32_t place = entry_of(base)->place;
    return place ? &twins.list[place - 1] : NULL;
}

static void index_twin(uint32_t index)
{
    const void *base = (__bridge const void *) twins.list[index].original;
    *entry_of(base) = (struct entry) {(uintptr_t) base, index + 1};
}

static void remove_twin(struct twin *twin)
{
    twin_bury(twin->texture);
    struct twin *last = &twins.list[--twins.count];
    *twin = *last;
    *last = (struct twin) {0};
}

static void index_twins(void)
{
    memset(twins.table, 0, sizeof(twins.table));
    for (uint32_t i = 0; i < twins.count; i++) {
        index_twin(i);
    }
    twin_generation++;
}

static struct twin *claim(id<MTLTexture> base)
{
    struct twin *known = twin_of((__bridge const void *) base);
    if (known) {
        return known;
    }
    if (twins.count == TWIN_LIMIT) {
        tween_break();
        return NULL;
    }

    struct twin *twin = &twins.list[twins.count];
    *twin = (struct twin) {
        .original = base,
        .used = tween_turn,
        .since = tween_turn,
        .stale = true,
    };
    index_twin(twins.count++);
    return twin;
}

bool twin_follow(id<MTLTexture> view)
{
    struct twin *twin = view ? claim(base_of(view)) : NULL;
    if (!twin) {
        return false;
    }

    if (twin->used + TWIN_STEADY < tween_turn) {
        twin->since = tween_turn;
    }
    twin->used = tween_turn;
    twin->stale |= twin->since == tween_turn;
    return twin->since != tween_turn;
}

static id<MTLTexture> create_twin(id<MTLTexture> base)
{
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor new];
    descriptor.textureType = base.textureType;
    descriptor.pixelFormat = base.pixelFormat;
    descriptor.width = base.width;
    descriptor.height = base.height;
    descriptor.depth = base.depth;
    descriptor.arrayLength = base.arrayLength;
    descriptor.mipmapLevelCount = base.mipmapLevelCount;
    descriptor.sampleCount = base.sampleCount;
    descriptor.usage = base.usage;
    descriptor.storageMode = MTLStorageModePrivate;
    descriptor.hazardTrackingMode = MTLHazardTrackingModeUntracked;
    id<MTLTexture> texture =
        [metal.device newTextureWithDescriptor:descriptor];
    assert(texture && "failed to create a twin");
    stream_reside(texture, true);

    return texture;
}

id<MTLTexture> twin_target(id<MTLTexture> view)
{
    id<MTLTexture> base = base_of(view);
    struct twin *twin = twin_of((__bridge const void *) base);
    if (!twin) {
        return view;
    }

    if (!twin->texture) {
        twin->texture = create_twin(base);
        twin_generation++;
    }
    twin->halfway = true;
    twin->waiting = twin->screen;
    id<MTLTexture> target = twin_view(view.gpuResourceID._impl);
    return target ? target : view;
}

void twin_spoil(id<MTLTexture> texture)
{
    struct twin *twin = twin_of((__bridge const void *) texture);
    if (twin) {
        twin->stale = true;
    }
}

void twins_spoil(void)
{
    for (uint32_t i = 0; i < twins.count; i++) {
        twins.list[i].stale = true;
    }
}

void twin_forget(const void *base)
{
    sights_remove(base);
    struct twin *twin = twin_of(base);
    if (twin) {
        remove_twin(twin);
        index_twins();
    }
}

void twins_encode(void)
{
    for (uint32_t i = 0; i < twins.count; i++) {
        struct twin *twin = &twins.list[i];
        bool left =
            twin->halfway && !twin->waiting && twin->used != tween_turn;
        if (twin->texture && (twin->stale || left)) {
            [encoder.compute copyFromTexture:twin->original
                                   toTexture:twin->texture];
            twin->stale = false;
            twin->halfway = false;
        }
    }
}

void twins_advance(void)
{
    uint32_t count = twins.count;
    for (uint32_t i = count; i-- > 0;) {
        if (twins.list[i].used + TWIN_IDLE < tween_turn) {
            remove_twin(&twins.list[i]);
        }
    }
    if (twins.count != count) {
        index_twins();
    }
    graves_empty();
}
