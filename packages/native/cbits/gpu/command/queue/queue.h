#pragma once

#include <pthread.h>
#include <stdatomic.h>

#include "gpu/gpu.h"

#define RING_COUNT      8192
#define SURFACE_COUNT   16
#define SUBCHANNELS     8
#define CHANNEL_COUNT   32
#define PRESENT_CHANNEL CHANNEL_COUNT
#define HOST_LIMIT      0x40

enum work_kind {
    WORK_ENTRY,
    WORK_WAIT,
    WORK_INCREMENT,
    WORK_PRESENT,
};

struct work {
    enum work_kind kind;
    uint32_t id;
    uint64_t value;
};

enum step {
    STEP_NONE,
    STEP_ALL,
    STEP_ONCE,
};

struct queue {
    struct channel channel;
    enum engine engines[SUBCHANNELS];
    uint32_t host[HOST_LIMIT];
    struct work ring[RING_COUNT];
    _Atomic uint32_t tail;
    _Atomic uint32_t head;
    const uint32_t *words;
    uint32_t left;
    uint64_t address;
    uint32_t remaining;
    uint32_t count;
    uint32_t method;
    uint32_t subchannel;
    enum step step;
    bool settles;
    bool blocked;
};

struct fifo {
    struct queue *_Atomic queues[CHANNEL_COUNT + 1];
    struct durian_surface surfaces[SURFACE_COUNT];
    pthread_mutex_t lock;
    pthread_cond_t space;
    _Atomic bool full;
};

extern struct fifo fifo;

bool host_write(struct queue *queue, uint32_t value);
bool entry_run(struct queue *queue, uint64_t entry);
