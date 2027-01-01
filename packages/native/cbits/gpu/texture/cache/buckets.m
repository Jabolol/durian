#import "gpu/texture/cache/cache.h"

#include <assert.h>
#include <stdlib.h>

#include "durian/kernel/memory.h"

#define BUCKET_BYTES 0x100000ull
#define BUCKET_COUNT (DURIAN_RAM_SIZE / BUCKET_BYTES)
#define FOUND_COUNT  0x10000

struct node {
    struct texture *texture;
    struct node *next;
};

static struct {
    struct node *lists[BUCKET_COUNT];
    struct texture *found[FOUND_COUNT];
    uint32_t found_count;
} buckets;

void buckets_link(struct texture *texture)
{
    struct range range = image_range(&texture->image);
    for (uint64_t i = range.start / BUCKET_BYTES; i * BUCKET_BYTES < range.end;
        i++) {
        struct node *node = malloc(sizeof(*node));
        *node = (struct node) {texture, buckets.lists[i]};
        buckets.lists[i] = node;
    }
}

void buckets_unlink(const struct texture *texture)
{
    struct range range = image_range(&texture->image);
    for (uint64_t i = range.start / BUCKET_BYTES; i * BUCKET_BYTES < range.end;
        i++) {
        struct node **link = &buckets.lists[i];
        while ((*link)->texture != texture) {
            link = &(*link)->next;
        }

        struct node *node = *link;
        *link = node->next;
        free(node);
    }
}

struct found buckets_collect(struct range range)
{
    struct found found = {.textures = buckets.found + buckets.found_count};
    for (uint64_t start = range.start; start < range.end;
        start = (start / BUCKET_BYTES + 1) * BUCKET_BYTES) {
        struct node *node = buckets.lists[start / BUCKET_BYTES];
        for (; node; node = node->next) {
            struct range other = image_range(&node->texture->image);
            bool counted = start > range.start && other.start < start;
            if (!counted && other.start < range.end
                && range.start < other.end) {
                assert(buckets.found_count < FOUND_COUNT
                    && "too many overlapping textures");
                buckets.found[buckets.found_count++] = node->texture;
                found.count++;
            }
        }
    }

    return found;
}

void buckets_forget(struct found found)
{
    buckets.found_count -= found.count;
}
