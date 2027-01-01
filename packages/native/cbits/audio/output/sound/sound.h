#pragma once

#include "durian/audio/sound.h"

#include <os/lock.h>

#include "audio/output/speaker/speaker.h"

enum {
    PLAYERS = 4,
    OUTPUTS = 8,
    BUFFERS = 32,
};

struct buffer {
    uint64_t tag;
    uint64_t address;
    uint64_t size;
    uint64_t sent;
    uint64_t end;
};

struct durian_output {
    struct durian_stream *stream;
    struct object *event;
    uint64_t appended;
    uint64_t sent;
    uint64_t finished;
    uint64_t released;
    struct buffer buffers[BUFFERS];
};

extern struct sound {
    os_unfair_lock lock;
    struct durian_renderer *players[PLAYERS];
    struct durian_output outputs[OUTPUTS];
} sound;

void sound_start(void);

void output_play(struct durian_output *output);
