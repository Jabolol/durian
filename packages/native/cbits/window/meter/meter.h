#pragma once

#include <stdint.h>
#include <sys/types.h>

struct measurement {
    double rate;
    double slowest;
    double shaders;
    double system;
    double graphics;
    double core;
    double compiler;
};

struct graphics_time {
    uint64_t ours;
    uint64_t all;
};

double energy_system(void);
double energy_of(pid_t process);
double energy_compiler(void);
double energy_graphics(void);
double energy_stored(void);
struct graphics_time graphics_time(void);

void meter_start(void);
struct measurement meter_read(void);
