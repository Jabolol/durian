#include <string.h>

#include "durian/kernel/memory.h"
#import "gpu/draw/draw.h"
#include "gpu/hash.h"

#define STREAM_COUNT 0x4000
#define SERIAL_COUNT 0x10000
#define BUFFER_BYTES 0x10000

struct stream {
    uint64_t key;
    uint64_t address;
    uint64_t epoch;
    uint32_t version;
    uint32_t copied_version;
    uint32_t copied_size;
};

static struct {
    struct stream streams[STREAM_COUNT];
    uint32_t count;
    uint64_t serials[SERIAL_COUNT];
    __strong id<MTLBuffer> empty;
} store;

void bindings_create(void)
{
    store.empty = metal_buffer(BUFFER_BYTES, MTLResourceStorageModeShared);
    headers_create();
}

static uint64_t *serial_of(uint64_t offset)
{
    return &store.serials[(offset >> 8) % SERIAL_COUNT];
}

static struct stream *stream_at(uint64_t offset)
{
    uint64_t key = offset + 1;
    uint32_t index =
        (uint32_t) hash_mix(key, 0x9e3779b97f4a7c15ull) % STREAM_COUNT;
    while (store.streams[index].key && store.streams[index].key != key) {
        index = (index + 1) % STREAM_COUNT;
    }

    return &store.streams[index];
}

static struct stream *start_stream(uint64_t offset)
{
    if (store.count > STREAM_COUNT / 2) {
        backend_finish();
        memset(store.streams, 0, sizeof(store.streams));
        store.count = 0;
    }

    struct stream *stream = stream_at(offset);
    if (!stream->key) {
        backend_settle(offset, BUFFER_BYTES);
        uint64_t serial = *serial_of(offset);
        if (serial >= metal.serial) {
            backend_submit();
        }
        backend_wait(serial);
        stream->key = offset + 1;
        store.count++;
    }

    return stream;
}

void constants_bind(struct channel *channel, uint32_t stage, uint32_t value)
{
    const uint32_t *registers = channel->registers[ENGINE_THREED];
    uint32_t slot = bits(value, 4, 5);
    if (slot >= CONSTANT_COUNT) {
        return;
    }

    struct constant_binding binding = {0};
    if (value & 1) {
        binding.address = pointer_at(registers + THREED_CONSTANT_HIGH);
        binding.size =
            smaller(registers[THREED_CONSTANT_SIZE] & 0x1ffff, BUFFER_BYTES);
    }

    struct constant_binding *bound = &channel->constants[stage][slot];
    if (bound->address != binding.address || bound->size != binding.size) {
        threed_flush();
        *bound = binding;
    }
}

static void write_words(
    uint64_t base, uint32_t offset, const uint32_t *values, uint64_t size)
{
    struct span start = address_span(base, 4);
    struct span span = address_span(base + offset, size);
    if (!start.size || span.size < size) {
        gpu_report("constants at %#llx are not mapped", base + offset);
        return;
    }

    start_stream(start.offset)->version++;
    memcpy(span.bytes, values, size);
    durian_memory_touch(span.offset, size);
}

void constants_write(
    struct channel *channel, const uint32_t *values, uint32_t count)
{
    uint32_t *registers = channel->registers[ENGINE_THREED];
    uint32_t offset = registers[THREED_CONSTANT_OFFSET] & 0xffff;
    threed_flush();
    write_words(pointer_at(registers + THREED_CONSTANT_HIGH), offset, values,
        4ull * count);
    registers[THREED_CONSTANT_OFFSET] = offset + 4 * count;
}

static uint64_t copy(uint64_t address, uint32_t size)
{
    struct block block = metal_upload(size, 256);
    address_read(address, block.bytes, size);
    return block.address;
}

uint64_t constant_address(
    const struct constant_binding *binding, uint32_t size)
{
    size = smaller(size, binding->size);
    if (!binding->address || !size) {
        return store.empty.gpuAddress;
    }

    struct span span = address_span(binding->address, size);
    if (span.size < size) {
        return copy(binding->address, size);
    }

    struct stream *stream = stream_at(span.offset);
    if (!stream->key) {
        *serial_of(span.offset) = metal.serial;
        return metal.ram_base + span.offset;
    }
    if (stream->epoch != metal.epoch
        || stream->copied_version != stream->version
        || stream->copied_size < size) {
        stream->address = copy(binding->address, size);
        stream->epoch = metal.epoch;
        stream->copied_version = stream->version;
        stream->copied_size = size;
    }

    return stream->address;
}

void bind_constants(struct bound *bound,
    const struct durian_shader_function *function,
    const struct constant_binding *constants)
{
    for (uint32_t i = 0; i < function->constant_count; i++) {
        struct durian_shader_constant use = function->constants[i];
        uint64_t address = constant_address(&constants[use.slot], use.size);
        uint32_t size = smaller(use.size, constants[use.slot].size);
        if (bound->addresses[i] != address || bound->sizes[i] != size) {
            bound->addresses[i] = address;
            bound->sizes[i] = size;
            packet_slot(ORDER_ADDRESS, bound->table, i)->segment =
                (struct segment) {address, size};
        }
    }
}
