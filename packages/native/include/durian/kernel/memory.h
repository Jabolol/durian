#pragma once

#include <stdbool.h>
#include <stdint.h>

#define DURIAN_PAGE_SIZE     0x1000ull
#define DURIAN_RAM_SIZE      0x180000000ull
#define DURIAN_ADDRESS_SPACE 0x8000000000ull

enum durian_permission {
    DURIAN_READ = 1,
    DURIAN_WRITE = 2,
    DURIAN_EXECUTE = 4,
};

void durian_memory_create(void);

uint8_t *durian_memory_ram(void);

void durian_memory_map(
    uint64_t address, uint64_t offset, uint64_t size, uint32_t permission);

void durian_memory_alias(
    uint64_t address, uint64_t source, uint64_t size, uint32_t permission);

void durian_memory_unmap(uint64_t address, uint64_t size);

void *durian_memory_pointer(uint64_t address, uint64_t size);

void *durian_memory_reach(uint64_t address, uint64_t size);

bool durian_memory_offset(uint64_t address, uint64_t *offset);

void durian_memory_watch(uint64_t offset, uint64_t size);

uint64_t durian_memory_version(uint64_t offset, uint64_t size);

void durian_memory_touch(uint64_t offset, uint64_t size);

void durian_memory_owe(uint64_t offset, uint64_t size);

void durian_memory_settle(uint64_t offset, uint64_t size);
