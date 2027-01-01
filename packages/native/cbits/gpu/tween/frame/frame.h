#pragma once

#import "gpu/tween/private.h"

#define DRAW_LIMIT  0x4000
#define USE_LIMIT   0x20000
#define BLOCK_LIMIT 0x4000
#define FRAME_TABLE 0x8000

struct arena {
    __strong id<MTLBuffer> buffer;
    uint64_t used;
};

struct constants {
    uint64_t address;
    uint64_t kept;
    uint64_t made;
    struct constants *before;
    uint32_t size;
    uint32_t uses;
    uint32_t depth_uses;
    bool guessed;
};

struct use {
    struct constants *block;
    uint32_t packet;
};

struct drawn {
    uint64_t key;
    struct drawn *next;
    struct drawn *last;
    struct drawn *before;
    struct use *uses;
    uint32_t use_count;
    bool guessed;
};

struct frame {
    struct drawn draws[DRAW_LIMIT];
    struct use uses[USE_LIMIT];
    struct constants blocks[BLOCK_LIMIT];
    struct entry draw_table[FRAME_TABLE];
    struct entry block_table[FRAME_TABLE];
    struct arena kept;
    uint32_t draw_count;
    uint32_t use_count;
    uint32_t block_count;
};

extern struct frames {
    struct frame *now;
    struct frame *before;
    struct arena made;
} frames;

struct member {
    struct drawn *draw;
    uint64_t address;
    bool taken;
};

struct family {
    struct member members[DRAW_LIMIT];
    uint32_t count;
};

void family_pair(struct drawn *now, struct drawn *before);
uint64_t copy_distance(const struct family *now, const struct family *before);
bool copies_pair(
    struct family *now, struct family *before, uint32_t use, uint64_t *steps);

void chunks_create(void);
void chunks_add(struct constants *block);
void chunks_encode(void);
