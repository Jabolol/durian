#include "gpu/command/queue/queue.h"

#define HOST_SET_OBJECT     0x00
#define HOST_SEMAPHORE_HIGH 0x04
#define HOST_PAYLOAD        0x06
#define HOST_SEMAPHORE      0x07
#define HOST_WAIT_VALUE     0x1c
#define HOST_SYNCPOINT      0x1d

#define SEMAPHORE_RELEASE  0x02
#define SEMAPHORE_ACQUIRES 0x0d
#define SEMAPHORE_ONE_WORD (1u << 24)

static enum engine engine_of(uint32_t class, uint32_t subchannel)
{
    switch (class) {
        case 0xb197: return ENGINE_THREED;
        case 0xb1c0: return ENGINE_COMPUTE;
        case 0xa140: return ENGINE_INLINE;
        case 0x902d: return ENGINE_TWOD;
        case 0xb0b5: return ENGINE_COPY;
        default: return smaller(subchannel, ENGINE_COUNT);
    }
}

static bool use_semaphore(const uint32_t *host, uint32_t operation)
{
    uint64_t address = pointer_at(host + HOST_SEMAPHORE_HIGH);
    if (operation & SEMAPHORE_RELEASE) {
        semaphore_release(
            address, host[HOST_PAYLOAD], !(operation & SEMAPHORE_ONE_WORD));
        return true;
    }

    return !(operation & SEMAPHORE_ACQUIRES)
        || semaphore_reached(address, host[HOST_PAYLOAD], operation & 0x1f);
}

static bool use_syncpoint(const uint32_t *host, uint32_t operation)
{
    uint32_t id = bits(operation, 8, 12);
    if (operation & 1) {
        fifo_increment(id);
        return true;
    }

    return syncpoint_queued(id, host[HOST_WAIT_VALUE]);
}

bool host_write(struct queue *queue, uint32_t value)
{
    queue->host[queue->method] = value;
    switch (queue->method) {
        case HOST_SET_OBJECT:
            queue->engines[queue->subchannel] =
                engine_of(value & 0xffff, queue->subchannel);
            return true;
        case HOST_SEMAPHORE: return use_semaphore(queue->host, value);
        case HOST_SYNCPOINT: return use_syncpoint(queue->host, value);
        default: return true;
    }
}
