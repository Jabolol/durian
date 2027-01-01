#include "gpu/command/queue/queue.h"
#include "gpu/metal/backend.h"

#define ENTRY_ADDRESS_MASK 0xfffffffffcull
#define ENTRY_SYNC         (1ull << 63)

enum header {
    HEADER_OLD_ALL,
    HEADER_ALL,
    HEADER_OLD_SAME,
    HEADER_SAME,
    HEADER_IMMEDIATE,
    HEADER_ONCE,
    HEADER_UNKNOWN,
    HEADER_END,
};

static void advance(struct queue *queue, uint32_t count)
{
    queue->method +=
        queue->step == STEP_ALL ? count : queue->step == STEP_ONCE;
    queue->step = queue->step == STEP_ONCE ? STEP_NONE : queue->step;
}

static void write_engine(
    struct queue *queue, const uint32_t *values, uint32_t count)
{
    struct channel *channel = &queue->channel;
    if (queue->method >= MACRO_BASE) {
        macro_call(channel, queue->method, values, count);
        queue->method += queue->step != STEP_NONE ? count : 0;
        return;
    }

    macro_flush(channel);
    enum engine engine = queue->engines[queue->subchannel];
    if (engine == ENGINE_COUNT) {
        return;
    }

    while (count) {
        uint32_t next = queue->step == STEP_ONCE ? 1 : count;
        engine_write(channel, engine, queue->method, values, next,
            queue->step == STEP_ALL);
        advance(queue, next);
        values += next;
        count -= next;
    }
}

static void read_header(struct queue *queue)
{
    static const enum step steps[8] = {
        [HEADER_OLD_ALL] = STEP_ALL,
        [HEADER_ALL] = STEP_ALL,
        [HEADER_ONCE] = STEP_ONCE,
    };
    uint32_t header = *queue->words++;
    uint32_t kind = bits(header, 29, 3);
    bool old = kind == HEADER_OLD_ALL || kind == HEADER_OLD_SAME;
    uint32_t count = old ? bits(header, 18, 11) : bits(header, 16, 13);
    queue->left--;
    queue->method = old ? bits(header, 2, 11) : bits(header, 0, 12);
    queue->subchannel = bits(header, 13, 3);
    queue->step = steps[kind];
    switch (kind) {
        case HEADER_IMMEDIATE:
            if (queue->method < HOST_LIMIT) {
                host_write(queue, count);
            } else {
                write_engine(queue, &count, 1);
            }
            break;
        case HEADER_UNKNOWN: break;
        case HEADER_END: queue->left = 0; break;
        case HEADER_OLD_ALL:
            queue->count = bits(header, 16, 2) ? 0 : count;
            break;
        default: queue->count = count; break;
    }
}

static bool write(struct queue *queue)
{
    const uint32_t *words = queue->words;
    bool host = queue->method < HOST_LIMIT;
    if (host && !host_write(queue, *words)) {
        return false;
    }

    uint32_t count = host ? 1 : smaller(queue->count, queue->left);
    queue->words += count;
    queue->left -= count;
    queue->count -= count;
    if (host) {
        advance(queue, 1);
    } else {
        write_engine(queue, words, count);
    }
    return true;
}

static void read_words(struct queue *queue)
{
    struct span span = address_span(queue->address, queue->remaining * 4ull);
    if (span.size < 4) {
        gpu_report("command list at %#llx is not mapped", queue->address);
        queue->remaining = 0;
        return;
    }

    if (queue->settles) {
        backend_settle(span.offset, span.size);
    }
    queue->words = (const uint32_t *) span.bytes;
    queue->left = (uint32_t) (span.size / 4);
    queue->address += queue->left * 4ull;
    queue->remaining -= queue->left;
}

bool entry_run(struct queue *queue, uint64_t entry)
{
    if (!queue->blocked) {
        queue->address = entry & ENTRY_ADDRESS_MASK;
        queue->remaining = (uint32_t) (entry >> 42 & 0x1fffff);
        queue->settles = entry & ENTRY_SYNC;
    }
    while (queue->left || queue->remaining) {
        if (!queue->left) {
            read_words(queue);
        } else if (!queue->count) {
            read_header(queue);
        } else if (!write(queue)) {
            return false;
        }
    }

    return true;
}
