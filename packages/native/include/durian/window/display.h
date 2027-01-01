#pragma once

#include <stdbool.h>
#include <stdint.h>

#include "durian/gpu/gpu.h"

struct object;

void durian_display_create(struct object *vsync, struct object *freed);

void durian_display_follow(uint64_t refresh, uint64_t period);

void durian_display_load(uint64_t bytes);

void durian_display_set_buffer(uint32_t slot, bool present);

int32_t durian_display_dequeue(bool wait);

uint32_t durian_display_queue(
    uint32_t slot, const struct durian_surface *surface);

void durian_display_reset(void);
