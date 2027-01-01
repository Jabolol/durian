#include <assert.h>

#include "durian/kernel/memory.h"
#include "memory/space.h"

#define BLOCK_SIZE    0x200000ull
#define TABLES_OFFSET 0x200000ull
#define ENTRY_COUNT   512ull

#define ENTRY_TABLE      3ull
#define ENTRY_BLOCK      1ull
#define ENTRY_USER       (1ull << 6)
#define ENTRY_READ_ONLY  (1ull << 7)
#define ENTRY_SHAREABLE  (3ull << 8)
#define ENTRY_ACCESSED   (1ull << 10)
#define ENTRY_NOT_GLOBAL (1ull << 11)
#define ENTRY_NO_KERNEL  (1ull << 53)
#define ENTRY_NO_USER    (1ull << 54)

static uint64_t next_table = TABLES_OFFSET;

static uint64_t *new_table(void)
{
    assert(next_table < KERNEL_SIZE && "out of page tables");
    uint64_t *table = (uint64_t *) (space.kernel + next_table);
    next_table += DURIAN_PAGE_SIZE;

    return table;
}

static uint64_t *child_table(uint64_t *table, uint64_t index)
{
    if (!table[index]) {
        table[index] =
            (KERNEL_BASE + kernel_offset(new_table())) | ENTRY_TABLE;
    }

    uint64_t physical = table[index] & ~(DURIAN_PAGE_SIZE - 1);
    return (uint64_t *) (space.kernel + (physical - KERNEL_BASE));
}

static uint64_t *page_entry(uint64_t address)
{
    uint64_t *middle =
        child_table(space.user_root, address >> 30 & (ENTRY_COUNT - 1));
    uint64_t *last = child_table(middle, address >> 21 & (ENTRY_COUNT - 1));

    return &last[address >> 12 & (ENTRY_COUNT - 1)];
}

static uint64_t entry_for(uint64_t frame, uint32_t permission)
{
    if (!permission) {
        return 0;
    }

    uint64_t entry = RAM_BASE + frame * DURIAN_PAGE_SIZE;
    entry |= ENTRY_TABLE | ENTRY_USER | ENTRY_SHAREABLE | ENTRY_ACCESSED;
    entry |= ENTRY_NOT_GLOBAL | ENTRY_NO_KERNEL;
    entry |= permission & DURIAN_WRITE ? 0 : ENTRY_READ_ONLY;
    entry |= permission & DURIAN_EXECUTE ? 0 : ENTRY_NO_USER;
    return entry;
}

void tables_create(void)
{
    space.user_root = new_table();
    space.kernel_root = new_table();

    uint64_t *blocks = child_table(space.kernel_root, 0);
    for (uint64_t offset = 0; offset < KERNEL_SIZE; offset += BLOCK_SIZE) {
        blocks[offset / BLOCK_SIZE] = (KERNEL_BASE + offset) | ENTRY_BLOCK
            | ENTRY_SHAREABLE | ENTRY_ACCESSED | ENTRY_NO_USER;
    }
}

static void map_page(uint64_t address, uint32_t frame, uint32_t permission)
{
    space.frames[address / DURIAN_PAGE_SIZE] = frame;
    uint64_t entry = entry_for(frame - 1ull, permission);
    __atomic_store_n(page_entry(address), entry, __ATOMIC_RELEASE);
}

static void flush_translations(void)
{
    for (uint32_t i = 0; i < CORE_COUNT; i++) {
        __atomic_store_n(&core_block(i)->flush, 1, __ATOMIC_RELEASE);
    }
}

void durian_memory_map(
    uint64_t address, uint64_t offset, uint64_t size, uint32_t permission)
{
    uint32_t frame = (uint32_t) (offset / DURIAN_PAGE_SIZE) + 1;
    for (uint64_t at = 0; at < size; at += DURIAN_PAGE_SIZE) {
        map_page(address + at, frame++, permission);
    }
    flush_translations();
}

void durian_memory_alias(
    uint64_t address, uint64_t source, uint64_t size, uint32_t permission)
{
    for (uint64_t at = 0; at < size; at += DURIAN_PAGE_SIZE) {
        uint32_t frame = space.frames[(source + at) / DURIAN_PAGE_SIZE];
        assert(frame && "the page is not mapped");
        map_page(address + at, frame, permission);
    }
    flush_translations();
}

void durian_memory_unmap(uint64_t address, uint64_t size)
{
    for (uint64_t at = 0; at < size; at += DURIAN_PAGE_SIZE) {
        map_page(address + at, 0, 0);
    }
    flush_translations();
}

void *durian_memory_pointer(uint64_t address, uint64_t size)
{
    if (address >= DURIAN_ADDRESS_SPACE
        || size > DURIAN_ADDRESS_SPACE - address) {
        return NULL;
    }

    const uint32_t *frames = &space.frames[address / DURIAN_PAGE_SIZE];
    uint64_t first = frames[0];
    uint64_t inside = address % DURIAN_PAGE_SIZE;
    for (uint64_t i = 1; i * DURIAN_PAGE_SIZE < inside + size; i++) {
        if (frames[i] != first + i) {
            return NULL;
        }
    }
    return first ? space.ram + (first - 1) * DURIAN_PAGE_SIZE + inside : NULL;
}

bool durian_memory_offset(uint64_t address, uint64_t *offset)
{
    const uint8_t *pointer = durian_memory_pointer(address, 1);
    *offset = (uint64_t) (pointer - space.ram);
    return pointer;
}
