#pragma once

#include <VideoToolbox/VideoToolbox.h>

#include "durian/gpu/video.h"
#include "video/h264/h264.h"

#define METHOD_COUNT    0x200
#define LENGTH_BYTES    4
#define REFERENCE_LIMIT 16

struct engine {
    uint32_t method;
    uint32_t registers[METHOD_COUNT];
};

struct decoder {
    VTDecompressionSessionRef session;
    CMVideoFormatDescriptionRef format;
    struct h264_sets sets;
    uint8_t *stream;
    size_t room;
    uint32_t reference_limit;
    uint32_t reference_count;
    bool was_reference;
};

struct durian_video {
    struct engine engines[2];
    struct decoder decoder;
    uint32_t class;
    uint32_t payload;
};

struct plane {
    uint32_t line;
    uint32_t rows;
    uint32_t pitch;
    uint32_t block_height;
};

void *video_pointer(uint32_t page, uint64_t size);

void video_touch(const void *pointer, uint64_t size);

void video_run(
    struct durian_video *video, const uint32_t *words, const uint32_t *end);

void converter_execute(const uint32_t *registers);

uint64_t tile_bytes(const struct plane *plane);

void tile_write(const struct plane *plane, uint8_t *tiled, uint8_t *linear);

void tile_read(const struct plane *plane, uint8_t *tiled, uint8_t *linear);

void session_change(struct decoder *decoder, const struct h264_sets *sets);

CVPixelBufferRef session_decode(struct decoder *decoder, size_t size);

void session_close(struct decoder *decoder);

void decoder_close(struct decoder *decoder);

void decoder_execute(struct decoder *decoder, const uint32_t *registers);
