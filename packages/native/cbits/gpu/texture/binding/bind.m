#include <string.h>

#include "gpu/command/maxwell.h"
#import "gpu/texture/binding/header.h"

void bound_address(struct bound *bound, uint32_t index, uint64_t address)
{
    if (bound->addresses[index] != address || bound->sizes[index]) {
        bound->addresses[index] = address;
        bound->sizes[index] = 0;
        stream_address(bound->table, index, address);
    }
}

static uint32_t handle_at(
    const struct constant_binding *binding, uint32_t offset)
{
    uint32_t handle = 0;
    if (offset + 4 <= binding->size) {
        address_read(binding->address + offset, &handle, sizeof(handle));
    }
    return handle;
}

static uint32_t sampler_index(const struct durian_shader_texture *use,
    const struct constant_binding *constants, uint32_t handle, bool linked)
{
    if (linked) {
        return handle & 0xfffff;
    }
    if (!use->separate) {
        return handle >> 20;
    }

    uint32_t word =
        handle_at(&constants[use->sampler_slot], use->sampler_offset);
    return word >> use->sampler_bit & 0xfff;
}

static bool is_same_handle(const struct durian_shader_texture *left,
    const struct durian_shader_texture *right)
{
    return !memcmp(
               left, right, offsetof(struct durian_shader_texture, dimension))
        && left->offset == right->offset
        && left->sampler_offset == right->sampler_offset;
}

static bool is_same_shape(
    const struct header *header, const struct durian_shader_texture *use)
{
    static const uint8_t coordinates[] = {1, 2, 3, 3, 1, 2};
    return header->layered == use->layered
        && coordinates[header->dimension] == coordinates[use->dimension];
}

static bool record(
    struct module_key *key, const struct durian_shader_texture *noted)
{
    for (uint32_t i = 0; i < key->texture_count; i++) {
        struct durian_shader_texture *known = &key->textures[i];
        if (is_same_handle(known, noted)) {
            bool changed = memcmp(known, noted, sizeof(*noted)) != 0;
            *known = *noted;
            return changed;
        }
    }
    if (key->texture_count == DURIAN_SHADER_TEXTURES) {
        return false;
    }

    key->textures[key->texture_count++] = *noted;
    return true;
}

static bool note_shape(const struct header *header,
    const struct durian_shader_texture *use, struct module_key *key)
{
    uint8_t component = header->image.format.kind;
    uint8_t dimension =
        is_same_shape(header, use) ? header->dimension : use->dimension;
    if (dimension == use->dimension
        && (component == use->component || use->shadow)) {
        return false;
    }

    struct durian_shader_texture noted = *use;
    noted.access = ACCESS_SAMPLED;
    noted.place = 0;
    noted.shadow = 0;
    noted.component = component;
    noted.dimension = dimension;
    return record(key, &noted);
}

bool bind_textures(struct bound *bound,
    const struct durian_shader_function *function,
    const struct constant_binding *constants, const uint32_t *registers,
    struct module_key *key)
{
    if (!function->texture_count) {
        return true;
    }

    bool agreed = true;
    bool linked = registers[THREED_SAMPLER_LINKED] & 1;
    uint64_t samplers = pointer_at(registers + THREED_SAMPLER_POOL_HIGH);
    headers_choose(pointer_at(registers + THREED_TEXTURE_POOL_HIGH),
        registers[THREED_TEXTURE_POOL_LIMIT] + 1);
    for (uint32_t i = 0; i < function->texture_count; i++) {
        const struct durian_shader_texture *use = &function->textures[i];
        uint32_t handle = handle_at(&constants[use->slot], use->offset);
        struct header *header = header_at(handle & 0xfffff);
        if (header->valid && note_shape(header, use, key)) {
            agreed = false;
            continue;
        }

        MTLResourceID texture = header_identity(header, use);
        uint32_t place = function->script ? use->place : i;
        if (texture._impl != bound->textures[place]._impl) {
            bound->textures[place] = texture;
            packet_slot(ORDER_TEXTURE, bound->table, place)->resource =
                texture;
        }
        if (use->access == ACCESS_SAMPLED) {
            MTLResourceID sampler = sampler_at(
                samplers, sampler_index(use, constants, handle, linked));
            bound->samplers_changed |=
                sampler._impl != bound->samplers[i]._impl;
            bound->samplers[i] = sampler;
        }
    }
    bound->samplers_changed |= bound->sampler_count < function->texture_count;

    return agreed;
}
