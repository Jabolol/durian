#pragma once

#include <stdint.h>

#define H264_SET_BYTES 1024

struct h264_reference {
    uint32_t : 12;
    uint32_t fields : 2;
    uint32_t : 18;
    uint32_t reserved[3];
};

struct h264_picture {
    uint32_t reserved[18];
    uint32_t stream_bytes;
    uint32_t slice_count;
    uint32_t history[2];
    uint32_t log2_max_order_minus4;
    uint32_t delta_order_zero;
    uint32_t frames_only;
    uint32_t width;
    uint32_t height;
    uint32_t tile_format : 2;
    uint32_t block_height : 3;
    uint32_t : 27;
    uint32_t entropy_coding;
    uint32_t order_present;
    uint32_t references[2];
    uint32_t deblocking_control;
    uint32_t redundant_count;
    uint32_t transform_8x8;
    uint32_t pitches[2];
    uint32_t luma_offsets[3];
    uint32_t chroma_offsets[3];
    uint32_t history_size;
    uint32_t : 1;
    uint32_t direct_8x8 : 1;
    uint32_t weighted : 1;
    uint32_t constrained_intra : 1;
    uint32_t is_reference : 1;
    uint32_t : 3;
    uint32_t log2_max_frame_minus4 : 4;
    uint32_t chroma_format : 2;
    uint32_t order_type : 2;
    int32_t quantizer_minus26 : 6;
    int32_t chroma_quantizer : 5;
    int32_t second_chroma_quantizer : 5;
    uint32_t weighted_pairs : 2;
    uint32_t surface : 7;
    uint32_t : 23;
    uint32_t order[2];
    struct h264_reference decoded[16];
    uint8_t scaling_4x4[6][16];
    uint8_t scaling_8x8[2][64];
    uint32_t views[12];
    uint32_t : 1;
    uint32_t lossless : 1;
    uint32_t : 30;
};

struct h264_sets {
    uint32_t sequence_bytes;
    uint32_t picture_bytes;
    uint8_t sequence[H264_SET_BYTES];
    uint8_t picture[H264_SET_BYTES];
};

uint32_t h264_picture_set(const uint8_t *slice);

void h264_write_sets(struct h264_sets *sets,
    const struct h264_picture *picture, uint32_t reference_count,
    uint32_t picture_set);
