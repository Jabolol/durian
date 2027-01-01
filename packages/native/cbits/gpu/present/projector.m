#include <assert.h>

#import "gpu/present/present.h"

#define HIGH_PRIORITY 0

@protocol Ranked
- (BOOL)setGPUPriority:(NSUInteger)priority;
@end

struct projector projector;

static uint64_t turns;

static id<MTL4CommandQueue> create_queue(void)
{
    id<MTL4CommandQueue> queue = [metal.device newMTL4CommandQueue];
    assert(queue && "failed to create a screen queue");
    if ([queue respondsToSelector:@selector(setGPUPriority:)]) {
        [(id<Ranked>) queue setGPUPriority:HIGH_PRIORITY];
    }

    return queue;
}

void present_create(CAMetalLayer *layer)
{
    projector.thread = dispatch_queue_create("durian screen",
        dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL,
            QOS_CLASS_USER_INTERACTIVE, 0));
    projector.queue = create_queue();
    projector.residency = [metal.device
        newResidencySetWithDescriptor:[MTLResidencySetDescriptor new]
                                error:nil];
    assert(projector.residency && "failed to create the projector");
    pool_create();
    painter_create();
    shot_create();
    [projector.residency commit];
    [projector.queue addResidencySet:projector.residency];
    [metal.queue addResidencySet:projector.residency];
    screen_create(layer);
}

static void copy(id<MTLTexture> source, uint32_t slot, bool between)
{
    metal_compute();
    struct packet *packet = packet_object(ORDER_COPY, source);
    packet->target = CFBridgingRetain(pool_picture(slot));
    packet->flag = between;
    backend_submit();
}

void project(const struct durian_surface *surface, id<MTLTexture> source,
    uint64_t show_at, bool between)
{
    uint64_t turn = ++turns;
    uint32_t slot = pool_take(source, turn);
    copy(source, slot, between);
    struct showing showing = {*surface, slot, turn, metal.serial - 1};
    dispatch_async(projector.thread, ^{
        if (between && screen_is_behind()) {
            screen_catch_up();
        } else {
            screen_show(&showing, show_at);
        }
        if (!between) {
            shot_keep(&showing);
        }
        pool_finish(turn);
    });
}
