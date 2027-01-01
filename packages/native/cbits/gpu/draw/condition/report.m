#include "gpu/command/maxwell.h"
#import "gpu/draw/condition/condition.h"

#define OPERATION_RELEASE 0
#define OPERATION_REPORT  2
#define SAMPLES_PASSED    2
#define SAMPLES_PASSED_64 21
#define RESET_SAMPLES     1

struct counter counter;

id<MTLBuffer> report_results(void)
{
    return counter.results;
}

void report_reserve(void)
{
    if (counter.slot - counter.first < COUNTER_LIMIT / 2) {
        return;
    }

    backend_finish();
    counter.carried += report_sum(counter.first, counter.slot);
    counter.first = counter.slot;
}

uint32_t report_slot(void)
{
    counter.slot += counter.used;
    counter.used = true;
    uint32_t index = counter.slot % COUNTER_LIMIT;
    ((uint64_t *) counter.results.contents)[index] = 0;
    return index * sizeof(uint64_t);
}

uint64_t report_sum(uint32_t first, uint32_t last)
{
    const uint64_t *results = counter.results.contents;
    uint64_t sum = 0;
    for (uint32_t i = first; i != last; i++) {
        sum += results[i % COUNTER_LIMIT];
    }

    return sum;
}

static void close_slot(void)
{
    if (counter.used) {
        pass_split_counter();
        counter.slot++;
        counter.used = false;
    }
}

void report_reset(uint32_t kind)
{
    if (kind == RESET_SAMPLES) {
        close_slot();
        counter.first = counter.slot;
        counter.carried = 0;
    }
}

void report_run(const uint32_t *registers, uint32_t value)
{
    uint32_t operation = bits(value, 0, 2);
    uint32_t kind = operation == OPERATION_REPORT ? bits(value, 23, 5) : 0;
    if (operation != OPERATION_RELEASE && operation != OPERATION_REPORT) {
        return;
    }

    struct action action = {
        .address = pointer_at(registers + THREED_REPORT_HIGH),
        .payload = kind ? 0 : registers[THREED_REPORT_PAYLOAD],
        .timestamp = !bits(value, 28, 1),
    };
    if (kind == SAMPLES_PASSED || kind == SAMPLES_PASSED_64) {
        close_slot();
        action.payload = counter.carried;
        action.first = counter.first;
        action.last = counter.slot;
    }
    backend_after(action);
}
