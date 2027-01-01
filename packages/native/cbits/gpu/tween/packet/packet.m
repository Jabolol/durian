#include <assert.h>
#include <stdlib.h>

#import "gpu/tween/private.h"

#define PACKET_STEP      0x10000
#define COLOR_COUNT      8
#define ATTACHMENT_COUNT (COLOR_COUNT + 2)

struct packets packets;

static bool computing;

struct packet *packet_append(const struct packet *packet)
{
    if (packets.count == packets.limit) {
        packets.limit += PACKET_STEP;
        packets.list =
            realloc(packets.list, packets.limit * sizeof(struct packet));
        assert(packets.list && "failed to grow the list of packets");
    }

    struct packet *copy = &packets.list[packets.count++];
    *copy = *packet;
    return copy;
}

static MTLRenderPassAttachmentDescriptor *attachment(
    MTL4RenderPassDescriptor *descriptor, uint32_t index)
{
    if (index < COLOR_COUNT) {
        return descriptor.colorAttachments[index];
    }

    return index == COLOR_COUNT ? descriptor.depthAttachment
                                : descriptor.stencilAttachment;
}

static void begin(const struct packet *packet)
{
    packets.quad = packet->order == ORDER_QUAD;
    packets.skipping = tween_resting;
    if (packets.skipping) {
        return;
    }

    MTL4RenderPassDescriptor *descriptor =
        [(__bridge MTL4RenderPassDescriptor *) packet->object copy];
    bool steady = false;
    for (uint32_t i = 0; i < ATTACHMENT_COUNT; i++) {
        steady |= twin_follow(attachment(descriptor, i).texture);
    }
    packets.shadow = !descriptor.colorAttachments[0].texture;
    packets.skipping = !steady;
    if (!steady) {
        return;
    }

    for (uint32_t i = 0; i < ATTACHMENT_COUNT; i++) {
        MTLRenderPassAttachmentDescriptor *target = attachment(descriptor, i);
        target.texture = twin_target(target.texture);
    }
    descriptor.visibilityResultBuffer = nil;
    struct packet *copy = packet_append(packet);
    copy->object = CFBridgingRetain(descriptor);
    copy->flag = true;
}

static void end(const struct packet *packet)
{
    if (computing) {
        computing = false;
    } else if (packets.skipping) {
        packets.skipping = false;
    } else {
        packet_append(packet);
    }
}

void tween_note(const struct packet *packet)
{
    if (packets.skipping && packet->order >= ORDER_STATE
        && packet->order <= ORDER_DRAW) {
        return;
    }

    switch (packet->order) {
        case ORDER_VERTICES:
        case ORDER_ADDRESS: packet_address(packet); return;
        case ORDER_TEXTURE: packet_texture(packet); return;
        case ORDER_PASS:
        case ORDER_QUAD: begin(packet); return;
        case ORDER_PIPELINE:
            packets.pipeline = packet->pipeline;
            if (packets.skipping) {
                return;
            }
            break;
        case ORDER_STATE:
        case ORDER_DEPTH: CFRetain(packet->object); break;
        case ORDER_DRAW: packet_draw(packet); return;
        case ORDER_END: end(packet); return;
        case ORDER_COMPUTE: computing = true; return;
        case ORDER_FILL: twin_spoil(packet->blit.texture); return;
        case ORDER_VIEW: sight_add((__bridge id) packet->object); return;
        case ORDER_DISCARD: twin_forget(packet->object); return;
        case ORDER_TABLES: packets.quad = packet->flag; break;
        case ORDER_FOLLOW:
        case ORDER_SAMPLER:
        case ORDER_STENCIL:
        case ORDER_VIEWPORT:
        case ORDER_SCISSOR:
        case ORDER_RASTER:
        case ORDER_BLEND_COLOR: break;
        default: return;
    }
    packet_append(packet);
}
