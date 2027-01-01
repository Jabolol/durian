#include "audio/render/renderer.h"

#include <assert.h>
#include <sys/mman.h>

#include "audio/render/parameters.h"

static void *allocate(malloc_zone_t *zone, size_t count, size_t size)
{
    void *memory = malloc_zone_calloc(zone, count, size);
    assert(memory && "failed to allocate renderer memory");
    return memory;
}

static void create_voices(struct durian_renderer *renderer, uint32_t count)
{
    malloc_zone_t *zone = renderer->zone;
    renderer->voice_count = count;
    renderer->voices = allocate(zone, count, sizeof(struct voice));
    renderer->channels = allocate(zone, count, sizeof(struct levels));
    renderer->states = allocate(zone, count, sizeof(struct voice_state));
    renderer->pool_count = renderer->effect_count + count * WAVE_BUFFERS;
    renderer->pools =
        allocate(zone, renderer->pool_count, sizeof(struct pool));
}

static void create_mixes(
    struct durian_renderer *renderer, uint32_t count, uint32_t buffers)
{
    malloc_zone_t *zone = renderer->zone;
    renderer->mix_count = count;
    renderer->mixes = allocate(zone, count, sizeof(struct mix));
    renderer->mix_order = allocate(zone, count, sizeof(uint32_t));
    renderer->mix_inputs = allocate(zone, count, sizeof(uint32_t));
    renderer->mix_buffer_count = buffers;
    renderer->depop = allocate(zone, buffers, sizeof(float));
    renderer->buffers = allocate(zone, buffers + 1, FRAME * sizeof(float));
}

static void create_splitters(struct durian_renderer *renderer,
    uint32_t splitters, uint32_t destinations)
{
    malloc_zone_t *zone = renderer->zone;
    if (renderer->revision < SPLITTER_REVISION || !splitters
        || !destinations) {
        return;
    }
    renderer->splitter_count = splitters;
    renderer->splitters = allocate(zone, splitters, sizeof(uint32_t));
    memset(renderer->splitters, 0xFF, splitters * sizeof(uint32_t));
    renderer->destination_count = destinations;
    renderer->destinations =
        allocate(zone, destinations, sizeof(struct destination));
    for (uint32_t i = 0; i < destinations; i++) {
        renderer->destinations[i].next = NO_DESTINATION;
        renderer->destinations[i].mix_id = UNUSED_MIX;
    }
}

static size_t effect_memory_size(const struct durian_renderer *renderer)
{
    return (size_t) renderer->effect_count * EFFECT_MEMORY * sizeof(float);
}

static void create_effects(struct durian_renderer *renderer, uint32_t count)
{
    malloc_zone_t *zone = renderer->zone;
    renderer->effect_count = count;
    renderer->effects = allocate(zone, count, sizeof(struct effect));
    renderer->effect_order = allocate(zone, count, sizeof(uint32_t));
    if (!count) {
        return;
    }
    float *memory = mmap(NULL, effect_memory_size(renderer),
        PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE | MAP_NORESERVE, -1, 0);
    assert(memory != MAP_FAILED && "failed to reserve effect memory");
    for (uint32_t i = 0; i < count; i++) {
        renderer->effects[i].memory = memory + (size_t) i * EFFECT_MEMORY;
    }
}

static void create_performance(
    struct durian_renderer *renderer, uint32_t count, uint32_t entries)
{
    malloc_zone_t *zone = renderer->zone;
    size_t size = sizeof(struct performance_record);
    renderer->performance = (struct performance) {
        .frames = allocate(zone, count, sizeof(struct performance_frame)),
        .frame_count = count,
        .limits = {entries, PERFORMANCE_DETAILS},
    };
    for (uint32_t i = 0; i < count; i++) {
        struct performance_frame *frame = &renderer->performance.frames[i];
        frame->records[0] = allocate(zone, entries, size);
        frame->records[1] = allocate(zone, PERFORMANCE_DETAILS, size);
    }
}

struct durian_renderer *durian_renderer_create(const void *data)
{
    const struct parameters *parameters = data;
    malloc_zone_t *zone = malloc_create_zone(0, 0);
    struct durian_renderer *renderer =
        allocate(zone, 1, sizeof(struct durian_renderer));
    renderer->zone = zone;
    renderer->lock = OS_UNFAIR_LOCK_INIT;
    renderer->revision = revision_of(parameters);
    renderer->user_revision = parameters->revision;
    renderer->sample_rate = parameters->sample_rate;
    renderer->sample_count = parameters->sample_count;
    renderer->sink_count = parameters->sink_count;
    renderer->sinks =
        allocate(zone, renderer->sink_count, sizeof(struct sink));
    create_effects(renderer, parameters->effect_count);
    create_voices(renderer, parameters->voice_count);
    create_mixes(
        renderer, parameters->sub_mix_count + 1, parameters->mix_buffer_count);
    create_splitters(
        renderer, parameters->splitter_count, parameters->destination_count);
    if (parameters->performance_frame_count) {
        create_performance(renderer, parameters->performance_frame_count + 1,
            entries_of(parameters));
    }
    durian_resampler_create(&renderer->resampler);
    durian_upsampler_create(renderer->upsampler);
    return renderer;
}

void durian_renderer_destroy(struct durian_renderer *renderer)
{
    if (renderer->effect_count) {
        munmap(renderer->effects->memory, effect_memory_size(renderer));
    }
    malloc_destroy_zone(renderer->zone);
}

static void render_voices(struct durian_renderer *renderer)
{
    for (uint32_t i = 0; i < renderer->voice_count; i++) {
        durian_voice_render(renderer, &renderer->voices[i]);
    }
    for (uint32_t i = 0; i < renderer->destination_count; i++) {
        struct destination *destination = &renderer->destinations[i];
        if (destination->mixed) {
            levels_settle(&destination->levels);
            destination->mixed = false;
        }
    }
}

static void render_mixes(struct durian_renderer *renderer)
{
    for (uint32_t i = 0; i < renderer->mix_order_count; i++) {
        uint32_t id = renderer->mix_order[i];
        if (id != FINAL_MIX && renderer->mixes[id].input.used) {
            durian_mix_render(renderer, id);
        }
    }
    durian_mix_render(renderer, FINAL_MIX);
}

void durian_renderer_render(struct durian_renderer *renderer)
{
    os_unfair_lock_lock(&renderer->lock);
    durian_performance_begin(renderer);
    memset(renderer->samples, 0, sizeof(renderer->samples));
    memset(renderer->buffers, 0,
        (renderer->mix_buffer_count + 1ull) * FRAME * sizeof(float));
    render_voices(renderer);
    render_mixes(renderer);
    for (uint32_t i = 0; i < renderer->sink_count; i++) {
        if (renderer->sinks[i].input.used) {
            durian_sink_render(renderer, &renderer->sinks[i]);
        }
    }
    durian_performance_end(renderer);
    renderer->elapsed_frames++;
    os_unfair_lock_unlock(&renderer->lock);
}
