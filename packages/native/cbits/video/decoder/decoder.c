#include <assert.h>
#include <stdlib.h>
#include <string.h>

#include "video/video.h"

#define METHOD_APPLICATION 0x80
#define METHOD_SETUP       0x101
#define METHOD_STREAM      0x102
#define METHOD_SLICES      0x104
#define METHOD_LUMA        0x10c
#define METHOD_CHROMA      0x11d

#define APPLICATION_H264 3
#define START_CODE_BYTES 3
#define SURFACE_COUNT    17
#define BLOCK_PIXELS     16
#define FRAME_OFFSET     2

void decoder_close(struct decoder *decoder)
{
    session_close(decoder);
    if (decoder->format) {
        CFRelease(decoder->format);
    }
    free(decoder->stream);
}

static void follow_references(
    struct decoder *decoder, const struct h264_picture *picture)
{
    uint32_t count = 0;
    for (uint32_t i = 0; i < REFERENCE_LIMIT; i++) {
        count += picture->decoded[i].fields != 0;
    }

    bool full = decoder->was_reference && count == decoder->reference_count;
    if (count > decoder->reference_limit) {
        decoder->reference_limit = REFERENCE_LIMIT;
    } else if (count && full) {
        decoder->reference_limit = count;
    }
    decoder->reference_count = count;
    decoder->was_reference = picture->is_reference;
}

static void follow_sets(struct decoder *decoder,
    const struct h264_picture *picture, const uint8_t *slice)
{
    follow_references(decoder, picture);
    struct h264_sets sets = {0};
    h264_write_sets(
        &sets, picture, decoder->reference_limit, h264_picture_set(slice));
    if (memcmp(&sets, &decoder->sets, sizeof(sets))) {
        session_change(decoder, &sets);
    }
}

static size_t copy_slices(struct decoder *decoder,
    const struct h264_picture *picture, const uint8_t *stream,
    const uint32_t *offsets)
{
    size_t room =
        picture->stream_bytes + (size_t) picture->slice_count * LENGTH_BYTES;
    if (room > decoder->room) {
        decoder->stream = reallocf(decoder->stream, room);
        assert(decoder->stream && "failed to allocate the video stream");
        decoder->room = room;
    }

    uint8_t *target = decoder->stream;
    for (uint32_t i = 0; i < picture->slice_count; i++) {
        uint32_t start = offsets[i] + START_CODE_BYTES;
        uint32_t end = offsets[i + 1];
        assert(end <= picture->stream_bytes && end >= start
            && "a video slice is out of range");
        uint32_t length = __builtin_bswap32(end - start);
        memcpy(target, &length, LENGTH_BYTES);
        memcpy(target + LENGTH_BYTES, stream + start, end - start);
        target += LENGTH_BYTES + end - start;
    }
    return (size_t) (target - decoder->stream);
}

static void store_plane(
    CVPixelBufferRef image, size_t index, uint32_t page, struct plane plane)
{
    uint8_t *linear = CVPixelBufferGetBaseAddressOfPlane(image, index);
    plane.pitch = (uint32_t) CVPixelBufferGetBytesPerRowOfPlane(image, index);
    uint64_t bytes = tile_bytes(&plane);
    uint8_t *tiled = video_pointer(page, bytes);
    assert(tiled && "a video surface is not mapped");
    tile_write(&plane, tiled, linear);
    video_touch(tiled, bytes);
}

static void store(CVPixelBufferRef image, const struct h264_picture *picture,
    const uint32_t *registers)
{
    assert(!picture->tile_format && "unsupported video surface layout");
    assert(picture->surface < SURFACE_COUNT && "unknown video surface");
    struct plane plane = {
        .line = picture->width * BLOCK_PIXELS,
        .rows = picture->height * BLOCK_PIXELS,
        .block_height = picture->block_height + 1,
    };
    uint32_t luma = registers[METHOD_LUMA + picture->surface]
        + picture->luma_offsets[FRAME_OFFSET];
    uint32_t chroma = registers[METHOD_CHROMA + picture->surface]
        + picture->chroma_offsets[FRAME_OFFSET];

    CVReturn ret =
        CVPixelBufferLockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
    assert(ret == kCVReturnSuccess && "failed to lock a video image");
    store_plane(image, 0, luma, plane);
    plane.rows /= 2;
    store_plane(image, 1, chroma, plane);
    CVPixelBufferUnlockBaseAddress(image, kCVPixelBufferLock_ReadOnly);
}

void decoder_execute(struct decoder *decoder, const uint32_t *registers)
{
    assert(registers[METHOD_APPLICATION] == APPLICATION_H264
        && "unsupported video codec");
    const struct h264_picture *picture =
        video_pointer(registers[METHOD_SETUP], sizeof(*picture));
    assert(picture && "the picture setup is not mapped");
    const uint8_t *stream =
        video_pointer(registers[METHOD_STREAM], picture->stream_bytes);
    const uint32_t *offsets = video_pointer(registers[METHOD_SLICES],
        (picture->slice_count + 1ull) * sizeof(uint32_t));
    assert(stream && offsets && "the video stream is not mapped");

    follow_sets(decoder, picture, stream + offsets[0] + START_CODE_BYTES);
    size_t size = copy_slices(decoder, picture, stream, offsets);
    CVPixelBufferRef image = session_decode(decoder, size);
    if (image) {
        store(image, picture, registers);
        CVPixelBufferRelease(image);
    }
}
