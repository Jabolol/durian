#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define DURIAN_PICTURE_WIDTH   1920
#define DURIAN_PICTURE_HEIGHT  1080
#define DURIAN_SYNCPOINT_COUNT 192
#define DURIAN_FENCE_LIMIT     4
#define DURIAN_LAYOUT_PITCH    UINT32_MAX

struct object;

struct durian_fence {
    uint32_t id;
    uint32_t value;
};

enum durian_transform {
    DURIAN_FLIP_HORIZONTAL = 1,
    DURIAN_FLIP_VERTICAL = 2,
    DURIAN_ROTATE_90 = 4,
};

enum durian_surface_format {
    DURIAN_SURFACE_RGB565 = 4,
    DURIAN_SURFACE_BGRA8 = 5,
};

struct durian_surface {
    uint64_t guest_address;
    uint32_t width;
    uint32_t height;
    uint32_t stride;
    uint32_t format;
    uint32_t block_height_log2;
    uint32_t transform;
    int32_t crop_left;
    int32_t crop_top;
    int32_t crop_right;
    int32_t crop_bottom;
    struct durian_fence fences[DURIAN_FENCE_LIMIT];
    uint32_t fence_count;
    uint32_t swap_interval;
    uint64_t show_at;
    uint64_t refresh;
};

void durian_gpu_create(void *metal_layer, bool smooth);

void durian_gpu_map(
    uint64_t gpu_address, uint64_t guest_address, uint64_t size);

void durian_gpu_unmap(uint64_t gpu_address, uint64_t size);

void durian_gpu_settle(uint64_t offset, uint64_t size);

void durian_gpu_submit(
    uint32_t channel, const uint64_t *entries, uint32_t count);

void durian_gpu_wait(uint32_t channel, uint32_t id, uint32_t value);

void durian_gpu_increment(uint32_t channel, uint32_t id);

void durian_gpu_present(const struct durian_surface *surface);

struct durian_showing {
    uint64_t frames;
    uint64_t shown_at;
    uint64_t longest;
};

void durian_gpu_restart_showing(void);

struct durian_showing durian_gpu_take_showing(void);

uint64_t durian_gpu_shaders_built(void);

bool durian_gpu_has_shown(void);

bool durian_gpu_screenshot(uint8_t *pixels);

uint32_t durian_syncpoint_read(uint32_t id);

uint32_t durian_syncpoint_reserve(uint32_t id, uint32_t count);

void durian_syncpoint_increment(uint32_t id);

void durian_syncpoint_notify(
    uint32_t id, uint32_t threshold, struct object *event);

void durian_syncpoint_cancel(struct object *event);
