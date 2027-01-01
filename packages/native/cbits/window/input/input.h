#pragma once

#include "durian/window/window.h"

#define POLL_PERIOD 4000000ull

struct reading {
    uint64_t buttons;
    float left[2];
    float right[2];
};

void shared_create(uint8_t *shared);

void shared_write(struct reading reading);
