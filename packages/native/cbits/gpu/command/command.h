#pragma once

#include <stdbool.h>
#include <stdint.h>

#define REGISTER_COUNT  0x1000
#define MACRO_BASE      0xe00
#define MACRO_WORDS     0x1000
#define MACRO_COUNT     0x80
#define PARAMETER_COUNT 0x4000
#define STAGE_COUNT     5
#define CONSTANT_COUNT  18

enum engine {
    ENGINE_THREED,
    ENGINE_COMPUTE,
    ENGINE_INLINE,
    ENGINE_TWOD,
    ENGINE_COPY,
    ENGINE_COUNT,
};

struct macro_operation {
    uint8_t kind;
    uint8_t assign;
    uint8_t exit;
    uint8_t target;
    uint8_t first;
    uint8_t second;
    uint8_t shift;
    uint8_t position;
    uint32_t mask;
    int32_t immediate;
};

struct macro_memory {
    struct macro_operation code[MACRO_WORDS];
    uint32_t start[MACRO_COUNT];
    uint32_t code_pointer;
    uint32_t start_pointer;
    uint32_t pending;
    uint32_t count;
    uint32_t parameters[PARAMETER_COUNT];
};

struct upload {
    uint64_t address;
    uint8_t *bytes;
    uint32_t launch;
    uint32_t size;
    uint32_t filled;
};

struct constant_binding {
    uint64_t address;
    uint32_t size;
};

struct channel {
    uint32_t registers[ENGINE_COUNT][REGISTER_COUNT];
    uint32_t shadow[REGISTER_COUNT];
    uint32_t shadow_mode;
    struct macro_memory macros;
    struct upload uploads[ENGINE_COUNT];
    struct constant_binding constants[STAGE_COUNT][CONSTANT_COUNT];
};

void semaphore_release(uint64_t address, uint32_t payload, bool timestamp);
bool semaphore_reached(uint64_t address, uint32_t value, uint32_t operation);

void syncpoint_queue(uint32_t id);
void syncpoint_finish(uint32_t id);
bool syncpoint_queued(uint32_t id, uint32_t value);

void fifo_create(void);
void fifo_wake(void);
void fifo_evict(uint64_t offset, uint64_t size);
void fifo_increment(uint32_t id);

void macro_upload(struct channel *channel, uint32_t word);
void macro_flush(struct channel *channel);
void macro_call(struct channel *channel, uint32_t method,
    const uint32_t *values, uint32_t count);

void engine_write(struct channel *channel, enum engine engine, uint32_t method,
    const uint32_t *values, uint32_t count, uint32_t step);
void twod_write(struct channel *channel, uint32_t method, uint32_t value);
void copy_write(struct channel *channel, uint32_t method, uint32_t value);
void upload_launch(
    struct channel *channel, enum engine engine, uint32_t launch);
void upload_words(struct channel *channel, enum engine engine,
    const uint32_t *words, uint32_t count);
