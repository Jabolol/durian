#import "gpu/texture/binding/header.h"

#include <assert.h>
#include <stdlib.h>
#include <string.h>

#define HEADER_LIMIT 0x100000
#define AHEAD_BYTES  0x1000000ull

static struct {
    struct header *all;
    uint64_t pool;
    uint32_t count;
    uint32_t next_ahead;
} headers;

void headers_create(void)
{
    headers.all =
        (struct header *) calloc(HEADER_LIMIT, sizeof(struct header));
    assert(headers.all && "failed to reserve texture headers");
}

void headers_choose(uint64_t pool, uint32_t count)
{
    metal.epoch += pool != headers.pool;
    headers.pool = pool;
    headers.count = count;
}

bool words_read(struct words *words, uint64_t pool, uint32_t index)
{
    struct words read;
    address_read(pool + (uint64_t) index * sizeof(read), &read, sizeof(read));
    bool changed = memcmp(words, &read, sizeof(read));
    *words = read;
    return changed;
}

struct header *header_at(uint32_t index)
{
    struct header *header = &headers.all[index];
    if (header->epoch == metal.epoch) {
        return header;
    }

    header->epoch = metal.epoch;
    const uint32_t *words = header->words.at;
    uint64_t offset;
    if (words_read(&header->words, headers.pool, index) || !header->valid
        || !address_offset(join(words[2] & 0xff, words[1]), &offset)
        || offset != header->image.offset) {
        metal_discard(header->texels);
        header->texels = nil;
        header->generation = 0;
        header_describe(header);
    }
    return header;
}

static uint64_t load_ahead(uint32_t index, const uint8_t *words)
{
    struct header *header = &headers.all[index];
    if (!memcmp(words, &header->words, sizeof(header->words))) {
        return 0;
    }

    header->epoch = 0;
    header_at(index);
    const struct image *image = &header->image;
    bool loaded = header->valid && !header->buffer && image->samples == 1
        && texture_ahead(image);
    return loaded ? image->size : 0;
}

void backend_ahead(void)
{
    struct span span = address_span(
        headers.pool, (uint64_t) headers.count * sizeof(struct words));
    uint32_t count = (uint32_t) (span.size / sizeof(struct words));
    uint64_t bytes = 0;
    @autoreleasepool {
        for (uint32_t i = 0; i < count && bytes < AHEAD_BYTES; i++) {
            uint32_t index = headers.next_ahead++ % count;
            bytes +=
                load_ahead(index, span.bytes + index * sizeof(struct words));
        }
    }
}
