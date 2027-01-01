#include <dispatch/dispatch.h>
#include <stdbool.h>
#include <time.h>

#include "durian/gpu/gpu.h"
#include "video/video.h"

#define CLASS_HOST      0x01
#define CLASS_CONVERTER 0x5d
#define CLASS_DECODER   0xf0

#define SIGNAL       0x00
#define HOST_PAYLOAD 0x4e
#define HOST_WAIT    0x50
#define UNIT_METHOD  0x10
#define UNIT_DATA    0x11
#define EXECUTE      0xc0

#define POLL_PERIOD (200 * NSEC_PER_USEC)

enum opcode {
    OPCODE_CLASS = 0,
    OPCODE_INCREMENTING = 1,
    OPCODE_CONSTANT = 2,
    OPCODE_MASK = 3,
    OPCODE_IMMEDIATE = 4,
};

static void write_host(
    struct durian_video *video, uint32_t offset, uint32_t value)
{
    if (offset == HOST_PAYLOAD) {
        video->payload = value;
    } else if (offset == HOST_WAIT) {
        struct timespec period = {.tv_nsec = POLL_PERIOD};
        while ((int32_t) (durian_syncpoint_read(value & 0xff) - video->payload)
            < 0) {
            nanosleep(&period, NULL);
        }
    }
}

static void write_unit(
    struct durian_video *video, uint32_t offset, uint32_t value)
{
    bool decodes = video->class == CLASS_DECODER;
    struct engine *engine = &video->engines[decodes];
    if (offset == UNIT_METHOD) {
        engine->method = value % METHOD_COUNT;
    } else if (offset == UNIT_DATA) {
        engine->registers[engine->method] = value;
        if (engine->method == EXECUTE && decodes) {
            decoder_execute(&video->decoder, engine->registers);
        } else if (engine->method == EXECUTE) {
            converter_execute(engine->registers);
        }
    }
}

static void store(struct durian_video *video, uint32_t offset, uint32_t value)
{
    if (offset == SIGNAL) {
        durian_syncpoint_increment(value & 0xff);
    } else if (video->class == CLASS_HOST) {
        write_host(video, offset, value);
    } else if (video->class == CLASS_CONVERTER
        || video->class == CLASS_DECODER) {
        write_unit(video, offset, value);
    }
}

static const uint32_t *write_masked(struct durian_video *video,
    uint32_t offset, uint32_t mask, const uint32_t *words)
{
    for (; mask; mask &= mask - 1) {
        store(video, offset + (uint32_t) __builtin_ctz(mask), *words++);
    }
    return words;
}

static const uint32_t *run_command(
    struct durian_video *video, const uint32_t *words, const uint32_t *end)
{
    uint32_t word = *words++;
    uint32_t opcode = word >> 28;
    uint32_t offset = word >> 16 & 0xfff;
    uint32_t count = word & 0xffff;
    switch (opcode) {
        case OPCODE_CLASS:
            video->class = word >> 6 & 0x3ff;
            return write_masked(video, offset, word & 0x3f, words);
        case OPCODE_INCREMENTING:
        case OPCODE_CONSTANT:
            for (uint32_t i = 0; i < count && words < end; i++) {
                uint32_t step = opcode == OPCODE_INCREMENTING ? i : 0;
                store(video, offset + step, *words++);
            }
            return words;
        case OPCODE_MASK: return write_masked(video, offset, count, words);
        case OPCODE_IMMEDIATE: store(video, offset, count); return words;
        default: return words;
    }
}

void video_run(
    struct durian_video *video, const uint32_t *words, const uint32_t *end)
{
    while (words < end) {
        words = run_command(video, words, end);
    }
}
