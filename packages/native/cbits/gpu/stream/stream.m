#include <assert.h>
#include <dispatch/dispatch.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>

#include "durian/host/host.h"
#include "durian/window/power.h"
#import "gpu/metal/metal.h"
#import "gpu/stream/encode/encoder.h"
#import "gpu/tween/tween.h"

#define PACKET_COUNT  0x10000u
#define PUBLISH_COUNT 64
#define SPIN_COUNT    4000

static struct {
    struct packet *packets;
    uint32_t head;
    uint32_t published;
    uint32_t known_tail;
    _Atomic uint32_t ready;
    _Atomic uint32_t tail;
    _Atomic bool sleeping;
    dispatch_semaphore_t wake;
} stream;

void packet_publish(void)
{
    stream.published = stream.head;
    atomic_store(&stream.ready, stream.head);
    if (atomic_load(&stream.sleeping)
        && atomic_exchange(&stream.sleeping, false)) {
        dispatch_semaphore_signal(stream.wake);
    }
}

struct packet *packet_next(enum order order)
{
    if (stream.head - stream.published == PUBLISH_COUNT) {
        packet_publish();
    }
    while (stream.head - stream.known_tail == PACKET_COUNT) {
        stream.known_tail =
            atomic_load_explicit(&stream.tail, memory_order_acquire);
        __builtin_arm_yield();
    }

    struct packet *packet = &stream.packets[stream.head++ % PACKET_COUNT];
    packet->order = (uint8_t) order;
    return packet;
}

struct packet *packet_slot(enum order order, enum table table, uint32_t index)
{
    struct packet *packet = packet_next(order);
    packet->table = (uint8_t) table;
    packet->index = index;
    return packet;
}

struct packet *packet_object(enum order order, id object)
{
    struct packet *packet = packet_next(order);
    packet->object = CFBridgingRetain(object);
    return packet;
}

void stream_address(enum table table, uint32_t index, uint64_t address)
{
    packet_slot(ORDER_ADDRESS, table, index)->segment =
        (struct segment) {address, 0};
}

void stream_end(void)
{
    packet_next(ORDER_END);
    packet_publish();
}

static uint32_t wait_for_packets(uint32_t tail)
{
    uint32_t spins = durian_power_spin(SPIN_COUNT);
    for (uint32_t i = 0; i < spins; i++) {
        uint32_t ready =
            atomic_load_explicit(&stream.ready, memory_order_acquire);
        if (ready != tail) {
            return ready;
        }
        __builtin_arm_yield();
    }

    atomic_store(&stream.sleeping, true);
    if (atomic_load(&stream.ready) == tail
        || !atomic_exchange(&stream.sleeping, false)) {
        dispatch_semaphore_wait(stream.wake, DISPATCH_TIME_FOREVER);
    }

    return atomic_load(&stream.ready);
}

static void stream_main(void)
{
    durian_host_thread("durian encoder");
    for (uint32_t tail = 0;;) {
        uint32_t ready = wait_for_packets(tail);
        @autoreleasepool {
            while (tail != ready) {
                const struct packet *packet =
                    &stream.packets[tail++ % PACKET_COUNT];
                if (metal.smooth) {
                    tween_note(packet);
                }
                encode_packet(packet);
                atomic_store_explicit(
                    &stream.tail, tail, memory_order_release);
            }
        }
    }
}

void stream_create(void)
{
    encoder_create();
    stream.packets =
        aligned_alloc(16384, PACKET_COUNT * sizeof(struct packet));
    assert(stream.packets && "failed to allocate the stream");
    stream.wake = dispatch_semaphore_create(0);
    durian_host_spawn(stream_main);
}
