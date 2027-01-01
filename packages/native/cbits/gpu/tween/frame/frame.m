#import "gpu/tween/frame/frame.h"

#include <string.h>

#define FRAME_COUNT 3
#define ARENA_BYTES 0x800000ull

struct frames frames;

static struct frame list[FRAME_COUNT];

static struct arena create_arena(void)
{
    return (struct arena) {
        .buffer = metal_buffer(ARENA_BYTES, MTLResourceStorageModePrivate),
    };
}

void tween_create(void)
{
    for (uint32_t i = 0; i < FRAME_COUNT; i++) {
        list[i].kept = create_arena();
    }
    frames.now = &list[0];
    frames.before = &list[1];
    frames.made = create_arena();
    chunks_create();
}

static void clear(struct frame *frame)
{
    if (!frame->draw_count) {
        return;
    }

    memset(frame->draw_table, 0, sizeof(frame->draw_table));
    memset(frame->block_table, 0, sizeof(frame->block_table));
    frame->draw_count = 0;
    frame->use_count = 0;
    frame->block_count = 0;
    frame->kept.used = 0;
}

void frames_forget(void)
{
    clear(frames.now);
    clear(frames.before);
}

void frames_advance(void)
{
    frames.before = frames.now;
    frames.now = &list[tween_turn % FRAME_COUNT];
    frames.made.used = 0;
    clear(frames.now);
}

bool frame_draw(uint64_t key)
{
    struct frame *frame = frames.now;
    if (frame->draw_count == DRAW_LIMIT) {
        tween_break();
        return false;
    }

    struct entry *entry = find(frame->draw_table, FRAME_TABLE, key);
    struct drawn *drawn = &frame->draws[frame->draw_count++];
    *drawn = (struct drawn) {
        .key = key,
        .last = drawn,
        .uses = &frame->uses[frame->use_count],
    };
    if (entry->place) {
        struct drawn *first = &frame->draws[entry->place - 1];
        first->last->next = drawn;
        first->last = drawn;
        drawn->last = NULL;
    } else {
        *entry = (struct entry) {key, frame->draw_count};
    }
    return true;
}

static struct constants *find_block(struct frame *frame, uint64_t address)
{
    struct entry *entry = find(frame->block_table, FRAME_TABLE, address);
    if (entry->place) {
        return &frame->blocks[entry->place - 1];
    }
    if (frame->block_count == BLOCK_LIMIT) {
        return NULL;
    }

    struct constants *block = &frame->blocks[frame->block_count++];
    *block = (struct constants) {.address = address};
    *entry = (struct entry) {address, frame->block_count};
    return block;
}

void frame_use(struct segment range, uint32_t packet, bool shadow)
{
    struct frame *frame = frames.now;
    struct constants *block = find_block(frame, range.address);
    if (!block || frame->use_count == USE_LIMIT) {
        tween_break();
        return;
    }

    block->size = larger(block->size, range.bytes);
    block->uses++;
    block->depth_uses += shadow;
    frame->uses[frame->use_count++] = (struct use) {block, packet};
    frame->draws[frame->draw_count - 1].use_count++;
}
