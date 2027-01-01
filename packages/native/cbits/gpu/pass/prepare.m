#include <string.h>

#import "gpu/pass/private.h"

#define FEED_PASSES 16

struct pass pass;

static struct {
    uint64_t epoch;
    uint64_t generation;
    uint32_t count;
} prepared;

static void attach(
    struct pass *next, uint32_t index, const struct image *image)
{
    struct placement place = texture_find(image, true);
    next->shape.width = smaller(next->shape.width, image->width);
    next->shape.height = smaller(next->shape.height, image->height);
    next->shape.samples = (uint16_t) image->samples;
    next->targets[index] = (struct attachment) {
        .texture = place.texture,
        .view = placement_view(place, image, MTLTextureSwizzleChannelsDefault),
        .level = place.level,
        .layers = image->depth > 1 ? image->depth : image->layers,
    };
}

static bool same(const struct attachment *left, const struct attachment *right)
{
    return left->texture == right->texture && left->view == right->view;
}

static bool is_masked(const uint32_t *registers, uint32_t index)
{
    uint32_t from = registers[THREED_SHARED_WRITE_MASK] & 1 ? 0 : index;
    return !(registers[THREED_WRITE_MASK + from] & 0x1111);
}

static void drop_twin(const uint32_t *registers, struct pass *next,
    uint32_t first, uint32_t second)
{
    next->has_twins = true;
    uint32_t dropped = is_masked(registers, second) ? second : first;
    if (is_masked(registers, dropped)) {
        next->twins[dropped] = (uint8_t) (first + second - dropped);
        next->targets[dropped] = (struct attachment) {0};
        next->shape.colors[dropped] = MTLPixelFormatInvalid;
        next->shape.kinds[dropped] = 0;
    }
}

static void attach_colors(const uint32_t *registers, struct pass *next)
{
    uint32_t select = registers[THREED_TARGET_SELECT];
    uint32_t count = smaller(bits(select, 0, 4), TARGET_COUNT);
    struct image image;
    for (uint32_t i = 0; i < count; i++) {
        if (target_color(registers, bits(select, 4 + 3 * i, 3), &image)) {
            attach(next, i, &image);
            next->shape.colors[i] = image.format.pixel;
            next->shape.kinds[i] = image.format.kind;
        }
    }

    memset(next->twins, TARGET_COUNT, sizeof(next->twins));
    for (uint32_t i = 1; i < TARGET_COUNT; i++) {
        for (uint32_t j = 0; j < i; j++) {
            if (next->targets[i].texture
                && same(&next->targets[i], &next->targets[j])) {
                drop_twin(registers, next, j, i);
            }
        }
    }
}

static struct pass collect(const uint32_t *registers)
{
    struct pass next = {
        .shape = {.width = UINT32_MAX, .height = UINT32_MAX, .samples = 1}};
    struct image image;
    attach_colors(registers, &next);
    if (target_depth(registers, &image)) {
        attach(&next, DEPTH_TARGET, &image);
        next.shape.depth = true;
        if (next.targets[DEPTH_TARGET].view.pixelFormat
            == MTLPixelFormatDepth32Float_Stencil8) {
            next.targets[STENCIL_TARGET] = next.targets[DEPTH_TARGET];
            next.shape.stencil = true;
        }
    }
    if (next.shape.width == UINT32_MAX) {
        next.shape.width =
            larger(bits(registers[THREED_SURFACE_CLIP_X], 16, 16), 1);
        next.shape.height =
            larger(bits(registers[THREED_SURFACE_CLIP_Y], 16, 16), 1);
    }

    return next;
}

static void replace(void)
{
    pass_end();
    if (++prepared.count % FEED_PASSES == 0
        && metal_completed() + 1 == metal.serial) {
        backend_submit();
    }
    threed.dirty |= GROUP_BLEND | GROUP_VIEWPORT | GROUP_SCISSOR
        | GROUP_ENVIRONMENT | GROUP_DEPTH;
}

void pass_prepare(const uint32_t *registers)
{
    uint32_t wanted = GROUP_TARGET | (pass.has_twins ? GROUP_BLEND : 0);
    if (!(threed.dirty & wanted) && prepared.epoch == metal.epoch
        && prepared.generation == textures_generation) {
        return;
    }

    struct pass next;
    do {
        prepared.generation = textures_generation;
        next = collect(registers);
    } while (prepared.generation != textures_generation);

    threed.dirty &= ~GROUP_TARGET;
    prepared.epoch = metal.epoch;
    bool current = !memcmp(&next.shape, &pass.shape, sizeof(next.shape));
    for (uint32_t i = 0; i <= DEPTH_TARGET; i++) {
        current = current && same(&next.targets[i], &pass.targets[i]);
    }
    if (!current) {
        replace();
    }
    pass = next;
}
