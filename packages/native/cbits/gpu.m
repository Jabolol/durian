#include "durian/gpu.h"
#import <Metal/Metal.h>
#include <string.h>

bool durian_probe_gpu(char *out, size_t size)
{
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) {
            return false;
        }

        strlcpy(out, device.name.UTF8String, size);
        return true;
    }
}
