#import "gpu/metal/metal.h"

#include <assert.h>
#include <stdarg.h>
#include <stdio.h>

#include "gpu/draw/state.h"
#import "gpu/metal/private.h"
#import "gpu/shader/script.h"
#import "gpu/tween/tween.h"

struct metal metal;

void gpu_report(const char *format, ...)
{
    va_list arguments;
    va_start(arguments, format);
    fputs("gpu: ", stderr);
    vfprintf(stderr, format, arguments);
    fputc('\n', stderr);
    va_end(arguments);
}

void durian_gpu_create(void *layer, bool smooth)
{
    @autoreleasepool {
        metal.device = MTLCreateSystemDefaultDevice();
        assert(metal.device && "no metal device");
        metal.smooth = smooth;
        metal.serial = 1;
        metal.epoch = 1;
        address_create();
        threed_create();
        batches_create();
        stream_create();
        uploads_create();
        pages_create();
        compiler_create();
        if (smooth) {
            tween_create();
        }
        textures_create();
        halves_create();
        scripts_create();
        finder_create();
        bindings_create();
        draws_create();
        transfers_create();
        twod_create();
        reports_create();
        present_create((__bridge CAMetalLayer *) layer);
        fifo_create();
    }
}

void backend_begin(void)
{
    @autoreleasepool {
        ram_follow();
        garbage_collect();
        metal.epoch++;
        textures_begin();
    }
}
