#include <assert.h>
#include <fcntl.h>
#include <unistd.h>

#include "durian/gpu/shader.h"
#include "durian/host/host.h"
#include "durian/kernel/kernel.h"
#include "durian/kernel/memory.h"
#include "durian/window/display.h"

static struct {
    int file;
    const struct durian_extent *extents;
    uint64_t count;
    dispatch_queue_t queue;
} storage;

static const struct durian_extent *find_extent(uint64_t offset)
{
    const struct durian_extent *extent = storage.extents;
    for (uint64_t count = storage.count; count > 1; count -= count / 2) {
        if (extent[count / 2].start <= offset) {
            extent += count / 2;
        }
    }
    return extent;
}

static void read_file(uint64_t source, uint8_t *target, uint64_t size)
{
    while (size) {
        ssize_t count = pread(storage.file, target, size, (off_t) source);
        assert(count > 0 && "failed to read the image");
        source += (uint64_t) count;
        target += count;
        size -= (uint64_t) count;
    }
}

static void read_guest(uint64_t source, uint64_t address, uint64_t size)
{
    while (size) {
        uint64_t page = DURIAN_PAGE_SIZE - address % DURIAN_PAGE_SIZE;
        bool whole = page >= size || durian_memory_pointer(address, size);
        uint64_t piece = whole ? size : page;
        uint8_t *target = durian_memory_reach(address, piece);
        assert(target && "a read goes to memory that is not mapped");
        read_file(source, target, piece);
        durian_memory_touch((uint64_t) (target - durian_memory_ram()), piece);
        source += piece;
        address += piece;
        size -= piece;
    }
}

static void read_image(uint64_t offset, uint64_t address, uint64_t size)
{
    const struct durian_extent *extent = find_extent(offset);
    const struct durian_extent *last = storage.extents + storage.count;
    for (; size && extent < last; extent++) {
        uint64_t skipped = offset - extent->start;
        uint64_t left = extent->size - skipped;
        uint64_t piece = left < size ? left : size;
        read_guest(extent->source + skipped, address, piece);
        offset += piece;
        address += piece;
        size -= piece;
    }
}

void durian_storage_create(
    const char *path, const struct durian_extent *extents, uint64_t count)
{
    storage.file = open(path, O_RDONLY);
    assert(storage.file >= 0 && "failed to open the image");
    storage.extents = extents;
    storage.count = count;
    storage.queue = durian_host_queue("durian storage");
}

void durian_storage_read(
    struct thread *thread, uint64_t offset, uint64_t address, uint64_t size)
{
    dispatch_async(storage.queue, ^{
        read_image(offset, address, size);
        durian_display_load(size);
        durian_shader_search(size);
        durian_shader_settle();
        durian_request_finish(thread);
    });
}
