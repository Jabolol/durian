#include <assert.h>

#import "gpu/present/present.h"

#define STUCK_PERIOD 10000

static struct {
    __strong id<MTLTexture> target;
    __strong id<MTLSharedEvent> done;
    struct showing last;
    uint64_t count;
} shot;

void shot_create(void)
{
    MTLTextureDescriptor *descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:SCREEN_FORMAT
                                     width:DURIAN_PICTURE_WIDTH
                                    height:DURIAN_PICTURE_HEIGHT
                                 mipmapped:NO];
    descriptor.usage = MTLTextureUsageShaderWrite;
    descriptor.storageMode = MTLStorageModeShared;
    shot.target = [metal.device newTextureWithDescriptor:descriptor];
    shot.done = [metal.device newSharedEvent];
    assert(shot.target && shot.done && "failed to create a screenshot");
    [projector.residency addAllocation:shot.target];
}

void shot_keep(const struct showing *showing)
{
    shot.last = *showing;
}

bool durian_gpu_screenshot(uint8_t *pixels)
{
    __block uint64_t count = 0;
    dispatch_sync(projector.thread, ^{
        if (shot.last.turn) {
            painter_paint(&shot.last, SHOT_SLOT, shot.target);
            count = ++shot.count;
            [projector.queue signalEvent:shot.done value:count];
        }
    });
    if (!count
        || ![shot.done waitUntilSignaledValue:count timeoutMS:STUCK_PERIOD]) {
        return false;
    }

    [shot.target getBytes:pixels
              bytesPerRow:DURIAN_PICTURE_WIDTH * 4
               fromRegion:MTLRegionMake2D(0, 0, DURIAN_PICTURE_WIDTH,
                              DURIAN_PICTURE_HEIGHT)
              mipmapLevel:0];
    return true;
}
