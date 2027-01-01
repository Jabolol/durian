#include <string.h>

#import "gpu/draw/draw.h"
#import "gpu/pass/private.h"

struct rendering rendering;

static struct {
    uint64_t dispatches;
    bool opening;
    bool counting;
    bool following;
} state;

static const struct clear *find_clear(uint32_t index)
{
    const struct clear *first = NULL;
    uint32_t layers = 0;
    for (uint32_t i = 0; i < rendering.clear_count; i++) {
        const struct clear *clear = &rendering.clears[i];
        if (clear->full && clear->index == index) {
            first = first ? first : clear;
            layers += !memcmp(&first->parameters, &clear->parameters,
                offsetof(typeof(clear->parameters), layer));
        }
    }

    return layers == pass.targets[index].layers ? first : NULL;
}

static MTLClearColor clear_color(const struct clear *clear)
{
    const uint32_t *raw = clear->parameters.color;
    uint32_t kind = pass.shape.kinds[clear->index];
    double values[4];
    for (uint32_t i = 0; i < 4; i++) {
        values[i] = kind == COMPONENT_FLOAT ? real(raw[i])
            : kind == COMPONENT_SINT        ? (double) (int32_t) raw[i]
                                            : (double) raw[i];
    }

    return MTLClearColorMake(values[0], values[1], values[2], values[3]);
}

static void attach(MTL4RenderPassDescriptor *descriptor, uint32_t index)
{
    static const struct clear none = {.parameters.depth = 1};
    const struct clear *found = find_clear(index);
    const struct clear *clear = found ? found : &none;
    MTLRenderPassAttachmentDescriptor *target;
    if (index == DEPTH_TARGET) {
        target = descriptor.depthAttachment;
        descriptor.depthAttachment.clearDepth = clear->parameters.depth;
    } else if (index == STENCIL_TARGET) {
        target = descriptor.stencilAttachment;
        descriptor.stencilAttachment.clearStencil = clear->parameters.color[0];
    } else {
        target = descriptor.colorAttachments[index];
        descriptor.colorAttachments[index].clearColor = clear_color(clear);
    }
    target.texture = pass.targets[index].view;
    target.loadAction = found ? MTLLoadActionClear : MTLLoadActionLoad;
    target.storeAction = MTLStoreActionStore;
}

static MTL4RenderPassDescriptor *describe(void)
{
    MTL4RenderPassDescriptor *descriptor = [MTL4RenderPassDescriptor new];
    uint32_t layers = 0;
    for (uint32_t i = 0; i < ATTACHMENT_COUNT; i++) {
        if (pass.targets[i].texture) {
            attach(descriptor, i);
            layers = larger(layers, pass.targets[i].layers);
        }
    }
    descriptor.renderTargetArrayLength = layers > 1 ? layers : 0;
    descriptor.renderTargetWidth = pass.shape.width;
    descriptor.renderTargetHeight = pass.shape.height;
    descriptor.defaultRasterSampleCount = pass.shape.samples;
    descriptor.visibilityResultBuffer = report_results();
    return descriptor;
}

static bool is_overwritten(uint32_t index)
{
    const struct attachment *target = &pass.targets[index];
    const struct image *image = &target->texture->image;
    const struct level *level = &target->texture->parts[target->level].level;
    bool stencil = index == DEPTH_TARGET && pass.shape.stencil;
    return find_clear(index) && (!stencil || find_clear(STENCIL_TARGET))
        && image->depth == 1 && image->layers == target->layers
        && level->width == pass.shape.width
        && level->height == pass.shape.height;
}

static void refresh(void)
{
    for (uint32_t i = 0; i <= DEPTH_TARGET; i++) {
        if (pass.targets[i].texture) {
            texture_refresh(pass.targets[i].texture, pass.targets[i].level, 1,
                is_overwritten(i));
        }
    }
    for (uint32_t i = 0; i <= DEPTH_TARGET; i++) {
        if (pass.targets[i].texture) {
            texture_written(pass.targets[i].texture, pass.targets[i].level);
        }
    }
}

static void start(void)
{
    struct clear clears[CLEAR_COUNT];
    uint32_t count = 0;
    for (uint32_t i = 0; i < rendering.clear_count; i++) {
        const struct clear *clear = &rendering.clears[i];
        if (!clear->full || !find_clear(clear->index)) {
            clears[count++] = *clear;
        }
    }

    uint64_t address = count ? clear_upload(clears, count) : 0;
    metal_end_compute();
    metal_record();
    packet_object(ORDER_PASS, describe())->flag =
        state.dispatches != metal.dispatches;
    state.dispatches = metal.dispatches;
    state.counting = false;
    state.following = false;
    rendering.open = true;
    rendering.clear_count = 0;
    for (uint32_t i = 0; i < count; i++) {
        clear_draw(&clears[i], address + i * sizeof(*clears));
    }
}

bool pass_open(void)
{
    bool disturbed = rendering.disturbed || !rendering.open;
    if (!rendering.open) {
        state.opening = true;
        refresh();
        start();
        state.opening = false;
    }
    rendering.disturbed = false;
    return disturbed;
}

void pass_follow(void)
{
    if (!state.following) {
        state.following = true;
        packet_next(ORDER_FOLLOW);
    }
}

void pass_count(bool counting)
{
    if (counting != state.counting) {
        state.counting = counting;
        uint32_t slot = counting ? report_slot() : 0;
        struct packet *packet = packet_next(ORDER_COUNT_SAMPLES);
        packet->flag = counting;
        packet->index = slot;
    }
}

void pass_split_counter(void)
{
    if (rendering.open) {
        pass_count(false);
    }
}

void pass_end(void)
{
    if (state.opening) {
        return;
    }
    if (rendering.clear_count) {
        pass_open();
    }
    if (rendering.open) {
        rendering.open = false;
        stream_end();
    }
}
