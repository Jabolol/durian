#include <assert.h>
#include <stdlib.h>

#include "durian/host/host.h"
#include "durian/kernel/memory.h"
#include "video/video.h"

#define PAGE_BITS     16
#define PAGE_BYTES    (1u << PAGE_BITS)
#define PAGE_COUNT    (1u << (32 - PAGE_BITS))
#define ADDRESS_SHIFT 8

static dispatch_queue_t queue;
static _Atomic uint64_t pages[PAGE_COUNT];

void *video_pointer(uint32_t page, uint64_t size)
{
    uint32_t address = page << ADDRESS_SHIFT;
    uint64_t base = pages[address >> PAGE_BITS];
    return base ? durian_memory_reach(base + address % PAGE_BYTES, size)
                : NULL;
}

void video_touch(const void *pointer, uint64_t size)
{
    const uint8_t *bytes = pointer;
    durian_memory_touch((uint64_t) (bytes - durian_memory_ram()), size);
}

void durian_video_map(uint32_t address, uint64_t guest_address, uint64_t size)
{
    for (uint64_t at = 0; at < size; at += PAGE_BYTES) {
        pages[(address + at) >> PAGE_BITS] = guest_address + at;
    }
}

struct durian_video *durian_video_open(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = durian_host_queue("durian video");
    });
    struct durian_video *video = calloc(1, sizeof(*video));
    assert(video && "failed to allocate a video channel");
    video->decoder.reference_limit = REFERENCE_LIMIT;
    return video;
}

void durian_video_close(struct durian_video *video)
{
    dispatch_async(queue, ^{
        decoder_close(&video->decoder);
        free(video);
    });
}

void durian_video_submit(
    struct durian_video *video, uint64_t guest_address, uint32_t count)
{
    dispatch_async(queue, ^{
        const uint32_t *words =
            durian_memory_pointer(guest_address, count * sizeof(uint32_t));
        assert(words && "the video commands are not mapped");
        video_run(video, words, words + count);
    });
}
