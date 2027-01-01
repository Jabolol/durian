#import "gpu/shader/pipeline.h"
#import "gpu/tween/private.h"

#define STAGES 2

struct picture {
    MTLResourceID real;
    MTLResourceID bound;
};

static struct {
    struct segment constants[STAGES][BUFFER_SLOTS];
    struct picture pictures[STAGES][TEXTURE_SLOTS];
    uint32_t generation;
} bound;

void packet_address(const struct packet *packet)
{
    if (packet->table < STAGES && packet->order == ORDER_ADDRESS
        && packet->segment.bytes) {
        bound.constants[packet->table][packet->index] = packet->segment;
    } else if (packet->table != TABLE_KERNEL) {
        packet_append(packet);
    }
}

static struct packet *append_slot(
    enum order order, uint32_t stage, uint32_t index)
{
    return packet_append(&(struct packet) {
        .order = order, .table = (uint8_t) stage, .index = index});
}

static void bind_picture(uint32_t stage, uint32_t index)
{
    struct picture *picture = &bound.pictures[stage][index];
    MTLResourceID texture = twin_resource(picture->real);
    if (picture->bound._impl != texture._impl) {
        picture->bound = texture;
        append_slot(ORDER_TEXTURE, stage, index)->resource = texture;
    }
}

void packet_texture(const struct packet *packet)
{
    if (packet->table < STAGES) {
        bound.pictures[packet->table][packet->index].real = packet->resource;
        bind_picture(packet->table, packet->index);
    } else if (packet->table == TABLE_QUAD) {
        packet_append(packet)->resource = twin_resource(packet->resource);
    }
}

static void bind_twins(void)
{
    if (bound.generation == twin_generation) {
        return;
    }

    for (uint32_t stage = 0; stage < STAGES; stage++) {
        for (uint32_t i = 0; i < TEXTURE_SLOTS; i++) {
            if (bound.pictures[stage][i].real._impl) {
                bind_picture(stage, i);
            }
        }
    }
    bound.generation = twin_generation;
}

static void bind_constants(void)
{
    for (uint32_t stage = 0; stage < STAGES; stage++) {
        for (uint32_t i = 0; i < packets.pipeline->constants[stage]; i++) {
            struct segment range = bound.constants[stage][i];
            frame_use(range, packets.count, packets.shadow);
            append_slot(ORDER_ADDRESS, stage, i)->segment = range;
        }
    }
}

static uint64_t key_of(const struct mesh *mesh)
{
    uint64_t key = mix((uintptr_t) packets.pipeline,
        (uint64_t) mesh->index_count << 32 | mesh->count);
    return mix(key ^ mesh->indices,
        (uint64_t) mesh->first << 32 | (uint32_t) mesh->base_vertex);
}

void packet_draw(const struct packet *packet)
{
    if (!packets.quad) {
        if (!frame_draw(key_of(&packet->mesh))) {
            return;
        }
        bind_constants();
        bind_twins();
    }
    packet_append(packet);
}
