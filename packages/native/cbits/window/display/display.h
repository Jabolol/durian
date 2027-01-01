#pragma once

#include "durian/window/display.h"

uint64_t pace_next(uint64_t last);

uint64_t pace_show_time(uint64_t now, uint32_t interval);

uint64_t pace_spare_refresh(uint32_t interval);
