#ifndef DURIAN_CPU_H
#define DURIAN_CPU_H

#include <stddef.h>
#include <stdint.h>

void durian_machine_create(void);

void durian_machine_destroy(void);

void durian_cpu_run(const uint32_t *instructions, size_t count,
    uint32_t *exit_reason, uint64_t *x0);

#endif
