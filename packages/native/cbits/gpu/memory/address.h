#pragma once

#include <stdbool.h>
#include <stdint.h>

struct span {
    uint8_t *bytes;
    uint64_t offset;
    uint64_t size;
};

void address_create(void);
bool address_offset(uint64_t address, uint64_t *offset);
struct span address_span(uint64_t address, uint64_t size);
void address_read(uint64_t address, void *out, uint64_t size);
uint32_t *address_pages(uint64_t *size);
void address_include(uint64_t offset, uint64_t size);
bool address_window(uint64_t *offset, uint64_t *size);
