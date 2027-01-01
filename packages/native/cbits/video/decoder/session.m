#import <Foundation/Foundation.h>
#include <assert.h>

#include "video/video.h"

static void take_image(__unused void *context, void *image, OSStatus status,
    __unused VTDecodeInfoFlags flags, CVImageBufferRef decoded,
    __unused CMTime time, __unused CMTime duration)
{
    if (status == noErr && decoded) {
        *(CVPixelBufferRef *) image = CVPixelBufferRetain(decoded);
    }
}

static void create(struct decoder *decoder)
{
    @autoreleasepool {
        NSString *hardware = (__bridge NSString *)
            kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder;
        NSDictionary *image = @{
            (id) kCVPixelBufferPixelFormatTypeKey :
                @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
            (id) kCVPixelBufferIOSurfacePropertiesKey : @{},
        };
        VTDecompressionOutputCallbackRecord callback = {take_image, NULL};
        OSStatus ret = VTDecompressionSessionCreate(
            NULL, decoder->format,
            (__bridge CFDictionaryRef)
                @{hardware : @YES},
            (__bridge CFDictionaryRef) image, &callback, &decoder->session);
        assert(ret == noErr && "failed to create the video decoder");
    }
}

void session_close(struct decoder *decoder)
{
    if (decoder->session) {
        VTDecompressionSessionInvalidate(decoder->session);
        CFRelease(decoder->session);
        decoder->session = NULL;
    }
}

void session_change(struct decoder *decoder, const struct h264_sets *sets)
{
    decoder->sets = *sets;
    if (decoder->format) {
        CFRelease(decoder->format);
    }

    const uint8_t *bytes[] = {sets->sequence, sets->picture};
    size_t sizes[] = {sets->sequence_bytes, sets->picture_bytes};
    OSStatus ret = CMVideoFormatDescriptionCreateFromH264ParameterSets(
        NULL, 2, bytes, sizes, LENGTH_BYTES, &decoder->format);
    assert(ret == noErr && "failed to describe the video");

    if (decoder->session
        && !VTDecompressionSessionCanAcceptFormatDescription(
            decoder->session, decoder->format)) {
        session_close(decoder);
    }
    if (!decoder->session) {
        create(decoder);
    }
}

CVPixelBufferRef session_decode(struct decoder *decoder, size_t size)
{
    CMBlockBufferRef block;
    OSStatus ret = CMBlockBufferCreateWithMemoryBlock(NULL, decoder->stream,
        size, kCFAllocatorNull, NULL, 0, size, 0, &block);
    assert(ret == noErr && "failed to wrap the video stream");
    CMSampleBufferRef sample;
    ret = CMSampleBufferCreateReady(
        NULL, block, decoder->format, 1, 0, NULL, 1, &size, &sample);
    assert(ret == noErr && "failed to create a video sample");

    CVPixelBufferRef image = NULL;
    ret = VTDecompressionSessionDecodeFrame(
        decoder->session, sample, 0, &image, NULL);
    if (ret == kVTInvalidSessionErr) {
        session_close(decoder);
        create(decoder);
    }
    CFRelease(sample);
    CFRelease(block);
    return image;
}
