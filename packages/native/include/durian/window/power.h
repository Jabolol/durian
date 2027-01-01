#pragma once

#include <stdbool.h>
#include <stdint.h>

struct object;

enum durian_power {
    DURIAN_POWER_AUTOMATIC,
    DURIAN_POWER_SAVING,
    DURIAN_POWER_FULL,
};

void durian_power_follow(void);

void durian_power_set(uint32_t wanted, bool small);

void durian_power_watch(struct object *event);

bool durian_power_saving(void);

bool durian_power_handheld(void);

uint32_t durian_power_spin(uint32_t wanted);
