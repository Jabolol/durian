#include "durian/window/window.h"

#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

#include "durian/gpu/gpu.h"

#define ROW_BYTES   (DURIAN_PICTURE_WIDTH * 4)
#define KEEP_PERIOD (10 * NSEC_PER_SEC)
#define DARK_STEP   0x3fc
#define DARK_LIMIT  24

static struct {
    dispatch_queue_t queue;
    dispatch_source_t timer;
    __strong NSURL *kept;
} album;

static CGContextRef create_canvas(void)
{
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef canvas = CGBitmapContextCreate(NULL, DURIAN_PICTURE_WIDTH,
        DURIAN_PICTURE_HEIGHT, 8, ROW_BYTES, space,
        (uint32_t) kCGBitmapByteOrder32Little
            | (uint32_t) kCGImageAlphaNoneSkipFirst);
    CGColorSpaceRelease(space);
    return canvas;
}

static bool is_dark(const uint8_t *pixels)
{
    for (size_t i = 0; i < ROW_BYTES * DURIAN_PICTURE_HEIGHT; i += DARK_STEP) {
        if (pixels[i] > DARK_LIMIT || pixels[i + 1] > DARK_LIMIT
            || pixels[i + 2] > DARK_LIMIT) {
            return false;
        }
    }
    return true;
}

static void write_picture(CGContextRef canvas, NSURL *file, CFStringRef type)
{
    CGImageRef image = CGBitmapContextCreateImage(canvas);
    NSMutableData *data = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData(
        (__bridge CFMutableDataRef) data, type, 1, NULL);
    CGImageDestinationAddImage(destination, image, NULL);
    if (CGImageDestinationFinalize(destination)) {
        [data writeToURL:file atomically:YES];
    }
    CFRelease(destination);
    CGImageRelease(image);
}

static void take(NSURL *file, CFStringRef type, bool dark)
{
    CGContextRef canvas = create_canvas();
    uint8_t *pixels = CGBitmapContextGetData(canvas);
    if (durian_gpu_screenshot(pixels) && (dark || !is_dark(pixels))) {
        write_picture(canvas, file, type);
    }
    CGContextRelease(canvas);
}

static void keep(__unused void *context)
{
    take(album.kept, CFSTR("public.heic"), false);
}

void durian_album_keep(const char *path)
{
    album.kept = [NSURL fileURLWithPath:@(path)];
    album.queue = dispatch_queue_create("durian album",
        dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL_WITH_AUTORELEASE_POOL, QOS_CLASS_UTILITY,
            0));
    album.timer =
        dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, album.queue);
    dispatch_source_set_timer(album.timer,
        dispatch_time(DISPATCH_TIME_NOW, KEEP_PERIOD), KEEP_PERIOD,
        NSEC_PER_SEC);
    dispatch_source_set_event_handler_f(album.timer, keep);
    dispatch_resume(album.timer);
}

void durian_album_update(void)
{
    dispatch_sync_f(album.queue, NULL, keep);
}

void durian_album_save(void)
{
    dispatch_async(album.queue, ^{
        NSDateFormatter *format = [NSDateFormatter new];
        format.dateFormat = @"'Pictures/durian' yyyy-MM-dd HH.mm.ss'.png'";
        NSURL *home = NSFileManager.defaultManager.homeDirectoryForCurrentUser;
        NSString *name = [format stringFromDate:[NSDate date]];
        NSURL *file = [home URLByAppendingPathComponent:name];
        take(file, CFSTR("public.png"), true);
    });
}
