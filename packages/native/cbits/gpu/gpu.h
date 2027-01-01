#pragma once

#include "durian/gpu/gpu.h"
#include "gpu/bits.h"
#include "gpu/command/command.h"
#include "gpu/memory/address.h"

#define CODE_LIMIT     0x40000u
#define PROGRAM_HEADER 0x50u

uint32_t program_measure(const uint8_t *code, uint32_t limit);
void half_prepare(const uint8_t *code, uint32_t size);
void finder_create(void);

void gpu_report(const char *format, ...) __attribute__((format(printf, 1, 2)));
