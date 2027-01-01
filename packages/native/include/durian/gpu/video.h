#pragma once

#include <stdint.h>

struct durian_video;

struct durian_video *durian_video_open(void);

void durian_video_close(struct durian_video *video);

void durian_video_map(uint32_t address, uint64_t guest_address, uint64_t size);

void durian_video_submit(
    struct durian_video *video, uint64_t guest_address, uint32_t count);
